begin;
-- Apply only after the shared schools_portal_session_context RPC is installed.
alter table schools_private.recruitment_applications add column portal_intake_id uuid;
create unique index recruitment_application_portal_intake
 on schools_private.recruitment_applications(school_id,portal_intake_id) where portal_intake_id is not null;
create table schools_private.recruitment_cvs(
 school_id uuid not null, application_id uuid not null,
 pdf bytea not null check(octet_length(pdf) between 12 and 2097152),
 uploaded_at timestamptz not null default clock_timestamp(),
 primary key(school_id,application_id),
 foreign key(school_id,application_id) references schools_private.recruitment_applications(school_id,id) on delete cascade
);
alter table schools_private.recruitment_cvs enable row level security;
revoke all on schools_private.recruitment_cvs from public,anon,authenticated,service_role;

create function public.schools_submit_verified_job_application(
 p_session text,p_school_id uuid,p_vacancy_id uuid,p_name text,p_message text,p_pdf_base64 text default null
) returns jsonb language plpgsql security definer set search_path='' as $$
declare
 ctx jsonb; intake uuid; verified_email text; application uuid; existing_vacancy uuid; content bytea;
 applicant_name text:=btrim(p_name); applicant_message text:=coalesce(btrim(p_message),'');
 day_utc date:=(statement_timestamp() at time zone 'UTC')::date;
 since timestamptz:=statement_timestamp()-interval '24 hours';
begin
 ctx:=public.schools_portal_session_context(p_session,'job',p_school_id);
 if ctx is null or ctx->>'intake_id' is null or ctx->>'email' is null then
  raise exception 'Verified application session required.' using errcode='42501';
 end if;
 intake:=(ctx->>'intake_id')::uuid;verified_email:=lower(btrim(ctx->>'email'));
 perform pg_advisory_xact_lock(hashtextextended('schools-careers:'||p_school_id::text,0));
 select a.id,a.vacancy_id into application,existing_vacancy from schools_private.recruitment_applications a
   where a.school_id=p_school_id and a.portal_intake_id=intake and a.email=verified_email;
 if found then
  if p_vacancy_id is distinct from existing_vacancy then raise exception 'The application is already submitted.' using errcode='22023';end if;
  return jsonb_build_object('application_id',application);
 end if;
 if coalesce(char_length(applicant_name),0) not between 1 and 120 or applicant_name ~ '[[:cntrl:]]'
  or char_length(applicant_message)>1500 or char_length(verified_email) not between 3 and 254
  or verified_email !~ '^[^[:space:]@]+@[^[:space:]@]+[.][^[:space:]@]+$' then
  raise exception 'Check the application details.' using errcode='22023';
 end if;
 if p_pdf_base64 is not null then
  if length(p_pdf_base64) not between 16 and 2796204 or length(p_pdf_base64)%4<>0
   or translate(p_pdf_base64,'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/=','')<>'' then
   raise exception 'Provide a PDF no larger than 2 MiB.' using errcode='22023';
  end if;
  begin content:=decode(p_pdf_base64,'base64');exception when invalid_parameter_value then
   raise exception 'Provide a PDF no larger than 2 MiB.' using errcode='22023';end;
  if octet_length(content) not between 12 and 2097152
   or substring(content for 5)<>convert_to('%PDF-','UTF8')
   or position(convert_to('%%EOF','UTF8') in substring(content from greatest(1,octet_length(content)-1023)))=0 then
   raise exception 'Provide a PDF no larger than 2 MiB.' using errcode='22023';
  end if;
 end if;
 perform 1 from public.schools s where s.id=p_school_id and s.status='active' for share;
 if not found then raise exception 'Vacancy unavailable.' using errcode='42501';end if;
 perform 1 from schools_private.recruitment_vacancies v where v.school_id=p_school_id and v.id=p_vacancy_id
  and v.status='published' and v.published_at is not null and v.closing_date>=day_utc for share;
 if not found then raise exception 'Vacancy unavailable.' using errcode='42501';end if;
 if (select count(*) from schools_private.recruitment_applications a where a.school_id=p_school_id and a.submitted_at>=since)>=120
  or (select count(*) from schools_private.recruitment_applications a where a.school_id=p_school_id and a.email=verified_email and a.submitted_at>=since)>=3 then
  raise exception 'Intake temporarily at capacity.' using errcode='54000';
 end if;
 insert into schools_private.recruitment_applications(school_id,vacancy_id,name,email,message,portal_intake_id)
  values(p_school_id,p_vacancy_id,applicant_name,verified_email,applicant_message,intake)
  on conflict(school_id,vacancy_id,email) do nothing returning id into application;
 if application is null then raise exception 'An application already exists for this vacancy.' using errcode='23505';end if;
 if content is not null then
  insert into schools_private.recruitment_cvs(school_id,application_id,pdf) values(p_school_id,application,content);
 end if;
 return jsonb_build_object('application_id',application);
end $$;
revoke all on function public.schools_submit_verified_job_application(text,uuid,uuid,text,text,text) from public,anon,authenticated,service_role;
grant execute on function public.schools_submit_verified_job_application(text,uuid,uuid,text,text,text) to service_role;
create or replace function public.schools_manage_recruitment(p_school_id uuid,p_action text,p_input jsonb default '{}')
returns jsonb language plpgsql security definer set search_path='' as $$
declare
 v schools_private.recruitment_vacancies;
 a schools_private.recruitment_applications;
 k uuid; expected timestamptz; lim integer; off integer;
 school_day date:=(statement_timestamp() at time zone 'UTC')::date;
 vacancy_role public.school_role;
 vacancy_title text; vacancy_location text; vacancy_description text; closes date;
 review_status text; notes text;
begin
 if auth.uid() is null or not coalesce(schools_private.has_role(p_school_id,array['owner','administrator']::public.school_role[]),false) then
  raise exception 'School recruitment access required.' using errcode='42501';
 end if;
 if jsonb_typeof(p_input) is distinct from 'object' then raise exception 'Invalid recruitment input.' using errcode='22023';end if;
 if p_action in ('vacancies','applications') then
  if coalesce(p_input->>'limit','25') !~ '^[0-9]{1,2}$' or coalesce(p_input->>'offset','0') !~ '^[0-9]{1,6}$' then
   raise exception 'Invalid recruitment page.' using errcode='22023';
  end if;
  lim:=least(51,greatest(1,coalesce((p_input->>'limit')::integer,25)));
  off:=coalesce((p_input->>'offset')::integer,0);
  if p_action='vacancies' then
   return (select coalesce(jsonb_agg(to_jsonb(x) order by x.updated_at desc,x.id desc),'[]'::jsonb) from (
    select j.id,j.title,j.role,j.location,j.description,j.closing_date,j.status,j.updated_at,
      (select count(*) from schools_private.recruitment_applications r where r.school_id=j.school_id and r.vacancy_id=j.id) application_count
    from schools_private.recruitment_vacancies j where j.school_id=p_school_id
    order by j.updated_at desc,j.id desc limit lim offset off
   ) x);
  end if;
  k:=(p_input->>'vacancy_id')::uuid;
  return (select coalesce(jsonb_agg(to_jsonb(x) order by x.submitted_at desc,x.id desc),'[]'::jsonb) from (
   select r.id,r.vacancy_id,r.name,r.email,r.message,r.status,r.review_notes,r.submitted_at,r.updated_at,(r.portal_intake_id is not null) contact_verified,
    exists(select 1 from schools_private.recruitment_cvs d where d.school_id=r.school_id and d.application_id=r.id) cv_available
   from schools_private.recruitment_applications r where r.school_id=p_school_id and r.vacancy_id=k
   order by r.submitted_at desc,r.id desc limit lim offset off
  ) x);
 end if;
 if p_action in ('create','edit') then
  vacancy_title:=btrim(p_input->>'title');vacancy_role:=(p_input->>'role')::public.school_role;
  vacancy_location:=btrim(p_input->>'location');vacancy_description:=btrim(p_input->>'description');closes:=(p_input->>'closing_date')::date;
  if coalesce(char_length(vacancy_title),0) not between 1 and 120 or vacancy_role is null or vacancy_role in ('owner','student','parent')
   or coalesce(char_length(vacancy_location),0) not between 1 and 120 or coalesce(char_length(vacancy_description),0) not between 1 and 5000
   or closes is null or not isfinite(closes) or closes<school_day then
   raise exception 'Enter a supported staff role, a job title, a location, a description and a current or future closing date.' using errcode='22023';
  end if;
  if p_action='create' then
   insert into schools_private.recruitment_vacancies(school_id,title,role,location,description,closing_date)
    values(p_school_id,vacancy_title,vacancy_role,vacancy_location,vacancy_description,closes) returning * into v;
   return jsonb_build_object('id',v.id,'status',v.status,'updated_at',v.updated_at);
  end if;
 end if;
 k:=(p_input->>'id')::uuid; expected:=(p_input->>'updated_at')::timestamptz;
 if p_action='download_cv' then
  return (select jsonb_build_object('pdf_base64',encode(d.pdf,'base64')) from schools_private.recruitment_cvs d
   where d.school_id=p_school_id and d.application_id=k);
 end if;
 if p_action in ('edit','publish','close') then
  select * into v from schools_private.recruitment_vacancies where school_id=p_school_id and id=k for update;
  if not found then raise exception 'Vacancy not available.' using errcode='42501';end if;
  if expected is null or expected<>v.updated_at then raise exception 'Vacancy changed. Reload and try again.' using errcode='40001';end if;
  if p_action='edit' and v.status in ('draft','published') then
   update schools_private.recruitment_vacancies set title=vacancy_title,role=vacancy_role,location=vacancy_location,description=vacancy_description,
    closing_date=closes,updated_at=clock_timestamp() where school_id=p_school_id and id=k returning * into v;
  elsif p_action='publish' and v.status='draft' and v.closing_date>=school_day then
   update schools_private.recruitment_vacancies set status='published',published_at=clock_timestamp(),updated_at=clock_timestamp()
    where school_id=p_school_id and id=k returning * into v;
  elsif p_action='close' and v.status='published' then
   update schools_private.recruitment_vacancies set status='closed',updated_at=clock_timestamp()
    where school_id=p_school_id and id=k returning * into v;
  else raise exception 'That vacancy action is unavailable.' using errcode='22023';
  end if;
  return jsonb_build_object('id',v.id,'status',v.status,'updated_at',v.updated_at);
 elsif p_action='review' then
  select * into a from schools_private.recruitment_applications where school_id=p_school_id and id=k for update;
  if not found then raise exception 'Application not available.' using errcode='42501';end if;
  if expected is null or expected<>a.updated_at then raise exception 'Application changed. Reload and try again.' using errcode='40001';end if;
  review_status:=p_input->>'status';notes:=coalesce(btrim(p_input->>'review_notes'),'');
  if review_status is null or review_status not in ('received','reviewing','interview','closed') or char_length(notes)>1500 then
   raise exception 'Invalid application review.' using errcode='22023';
  end if;
  update schools_private.recruitment_applications set status=review_status,review_notes=notes,updated_at=clock_timestamp()
   where school_id=p_school_id and id=k returning * into a;
  return jsonb_build_object('id',a.id,'status',a.status,'review_notes',a.review_notes,'updated_at',a.updated_at);
 end if;
 raise exception 'Invalid recruitment action.' using errcode='22023';
end $$;

notify pgrst,'reload schema';
commit;
