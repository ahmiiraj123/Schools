begin;
create table schools_private.recruitment_vacancies(
 school_id uuid not null references public.schools(id), id uuid not null default gen_random_uuid(),
 title text not null check(char_length(btrim(title)) between 1 and 120),
 role public.school_role not null check(role not in ('owner','student','parent')),
 location text not null check(char_length(btrim(location)) between 1 and 120),
 description text not null check(char_length(btrim(description)) between 1 and 5000),
 closing_date date not null check(isfinite(closing_date)),
 status text not null default 'draft' check(status in ('draft','published','closed')),
 published_at timestamptz,
 updated_at timestamptz not null default clock_timestamp(),
 primary key(school_id,id),
 check((status='draft')=(published_at is null))
);
create index recruitment_public_vacancies on schools_private.recruitment_vacancies(school_id,closing_date,id) where status='published';
create table schools_private.recruitment_applications(
 school_id uuid not null, vacancy_id uuid not null, id uuid not null default gen_random_uuid(),
 name text not null check(char_length(btrim(name)) between 1 and 120),
 email text not null check(char_length(email) between 3 and 254 and email=lower(btrim(email))),
 message text not null default '' check(char_length(message)<=1500),
 status text not null default 'received' check(status in ('received','reviewing','interview','closed')),
 review_notes text not null default '' check(char_length(review_notes)<=1500),
 submitted_at timestamptz not null default clock_timestamp(),
 updated_at timestamptz not null default clock_timestamp(),
 primary key(school_id,id),
 foreign key(school_id,vacancy_id) references schools_private.recruitment_vacancies(school_id,id),
 unique(school_id,vacancy_id,email)
);
create index recruitment_applications_inbox on schools_private.recruitment_applications(school_id,vacancy_id,submitted_at desc,id desc);
create index recruitment_applications_cooldown on schools_private.recruitment_applications(school_id,submitted_at desc);
alter table schools_private.recruitment_vacancies enable row level security;
alter table schools_private.recruitment_applications enable row level security;
revoke all on schools_private.recruitment_vacancies,schools_private.recruitment_applications from public,anon,authenticated,service_role;

create function public.schools_manage_recruitment(p_school_id uuid,p_action text,p_input jsonb default '{}')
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
   select r.id,r.vacancy_id,r.name,r.email,r.message,r.status,r.review_notes,r.submitted_at,r.updated_at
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

create function public.schools_public_careers(p_school_slug text,p_action text,p_input jsonb default '{}')
returns jsonb language plpgsql security definer set search_path='' as $$
declare
 school_key uuid; school_name text; vacancy_key uuid; applicant_name text; applicant_email text; applicant_message text;
 day_utc date:=(statement_timestamp() at time zone 'UTC')::date;
 submitted_since timestamptz:=statement_timestamp()-interval '24 hours';
begin
 select s.id,s.name into school_key,school_name from public.schools s where s.slug=p_school_slug and s.status='active';
 if not found then return null;end if;
 if p_action='list' then
  return jsonb_build_object('school_name',school_name,'vacancies',(select coalesce(jsonb_agg(to_jsonb(x) order by x.closing_date,x.id),'[]'::jsonb) from (
   select v.id,v.title,v.role,v.location,v.description,v.closing_date
   from schools_private.recruitment_vacancies v where v.school_id=school_key and v.status='published' and v.published_at is not null
    and v.closing_date>=day_utc order by v.closing_date,v.id limit 100
  ) x));
 end if;
 if p_action<>'apply' or jsonb_typeof(p_input) is distinct from 'object' then return null;end if;
 vacancy_key:=(p_input->>'vacancy_id')::uuid;applicant_name:=btrim(p_input->>'name');applicant_email:=lower(btrim(p_input->>'email'));
 applicant_message:=coalesce(btrim(p_input->>'message'),'');
 if coalesce(char_length(applicant_name),0) not between 1 and 120 or coalesce(char_length(applicant_email),0) not between 3 and 254
  or applicant_email !~ '^[^[:space:]@]+@[^[:space:]@]+[.][^[:space:]@]+$' or char_length(applicant_message)>1500 then
  raise exception 'Invalid application.' using errcode='22023';
 end if;
 -- Serialize each school's public writes so daily admission/rate checks are atomic.
 perform pg_advisory_xact_lock(hashtextextended('schools-careers:'||school_key::text,0));
 perform 1 from public.schools s where s.id=school_key and s.status='active' for share;
 if not found then return null;end if;
 perform 1 from schools_private.recruitment_vacancies v where v.school_id=school_key and v.id=vacancy_key
  and v.status='published' and v.published_at is not null and v.closing_date>=day_utc for share;
 if not found then return null;end if;
 if exists(select from schools_private.recruitment_applications a where a.school_id=school_key and a.vacancy_id=vacancy_key and a.email=applicant_email) then
  return jsonb_build_object('ok',true);
 end if;
 if (select count(*) from schools_private.recruitment_applications a where a.school_id=school_key and a.submitted_at>=submitted_since)>=120 then
  raise exception 'Intake temporarily at capacity.' using errcode='54000';
 end if;
 if (select count(*) from schools_private.recruitment_applications a where a.school_id=school_key and a.email=applicant_email and a.submitted_at>=submitted_since)>=3 then
  raise exception 'Intake temporarily at capacity.' using errcode='54000';
 end if;
 insert into schools_private.recruitment_applications(school_id,vacancy_id,name,email,message)
  values(school_key,vacancy_key,applicant_name,applicant_email,applicant_message) on conflict(school_id,vacancy_id,email) do nothing;
 return jsonb_build_object('ok',true);
end $$;
revoke all on function public.schools_manage_recruitment(uuid,text,jsonb),public.schools_public_careers(text,text,jsonb) from public,anon,authenticated,service_role;
grant execute on function public.schools_manage_recruitment(uuid,text,jsonb) to authenticated;
grant execute on function public.schools_public_careers(text,text,jsonb) to service_role;
notify pgrst,'reload schema';
commit;
