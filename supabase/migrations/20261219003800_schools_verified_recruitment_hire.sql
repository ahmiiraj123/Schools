begin;
create table schools_private.recruitment_hires(
 school_id uuid not null, application_id uuid not null, invite_id uuid not null unique
   references schools_private.onboarding_invites(id),
 approved_by uuid not null references auth.users(id), approved_at timestamptz not null default clock_timestamp(),
 primary key(school_id,application_id),
 foreign key(school_id,application_id) references schools_private.recruitment_applications(school_id,id)
);
alter table schools_private.recruitment_hires enable row level security;
revoke all on schools_private.recruitment_hires from public,anon,authenticated,service_role;

create function public.schools_reserve_recruitment_hire(p_actor_id uuid,p_school_id uuid,p_application_id uuid)
returns jsonb language plpgsql security definer set search_path='' as $$
declare a schools_private.recruitment_applications; target_role public.school_role;
 reservation jsonb; prior schools_private.onboarding_invites;
begin
 -- The Edge handler supplies p_actor_id only after the existing AAL2 owner actor RPC.
 perform 1 from public.schools where id=p_school_id and status='active' for update;
 if not found then return jsonb_build_object('code','not_authorized');end if;
 perform 1 from public.school_memberships where school_id=p_school_id and user_id=p_actor_id and role='owner' and active for share;
 if not found then return jsonb_build_object('code','not_authorized');end if;
 select * into a from schools_private.recruitment_applications where school_id=p_school_id and id=p_application_id for update;
 if not found or a.portal_intake_id is null then return jsonb_build_object('code','invalid_request');end if;
 select i.* into prior from schools_private.recruitment_hires h join schools_private.onboarding_invites i on i.id=h.invite_id
  where h.school_id=p_school_id and h.application_id=p_application_id;
 if found then
  if prior.state='accepted' or (prior.state='sent' and prior.expires_at>now()) then return jsonb_build_object('code','hire_already_approved');end if;
  return jsonb_build_object('code','invite_needs_review');
 end if;
 if a.status not in ('received','reviewing','interview') then return jsonb_build_object('code','invalid_request');end if;
 select v.role into target_role from schools_private.recruitment_vacancies v where v.school_id=p_school_id and v.id=a.vacancy_id for share;
 if target_role is null or target_role not in ('principal','vice_principal','administrator','receptionist','accountant','hr_manager',
   'teacher','librarian','transport_manager','driver','exam_officer','support_staff','nurse') then return jsonb_build_object('code','invalid_request');end if;
 if exists(select 1 from public.school_memberships m join auth.users u on u.id=m.user_id
  where m.school_id=p_school_id and lower(btrim(u.email))=a.email) then
  return jsonb_build_object('code','hire_membership_review');
 end if;
 reservation:=schools_private.onboarding_reserve(p_actor_id,p_school_id,'staff',a.email,target_role,null);
 if reservation->>'code'<>'reserved' then return reservation;end if;
 insert into schools_private.recruitment_hires(school_id,application_id,invite_id,approved_by)
 values(p_school_id,p_application_id,(reservation->>'invite_id')::uuid,p_actor_id);
 perform schools_private.log_write(p_school_id,'recruitment.hire_requested',p_application_id);
 return reservation || jsonb_build_object('email',a.email);
end $$;
revoke all on function public.schools_reserve_recruitment_hire(uuid,uuid,uuid) from public,anon,authenticated,service_role;
grant execute on function public.schools_reserve_recruitment_hire(uuid,uuid,uuid) to service_role;
create or replace function schools_private.accept_onboarding_invite(p_invite_id uuid)
returns jsonb language plpgsql security definer set search_path='' as $f$
declare caller uuid:=auth.uid(); school uuid; i schools_private.onboarding_invites; em text; cur_time timestamptz:=now(); existing_active boolean;
begin
 if caller is null then raise exception 'Invitation unavailable' using errcode='42501'; end if;
 select lower(btrim(u.email)) into em from auth.users u where u.id=caller and u.email_confirmed_at is not null for share;
 if em is null then raise exception 'Invitation unavailable' using errcode='42501'; end if;
 select school_id into school from schools_private.onboarding_invites where id=p_invite_id and auth_user_id=caller;
 perform 1 from public.schools where id=school and status='active' for share;
 if not found then raise exception 'Invitation unavailable' using errcode='42501'; end if;
 select * into i from schools_private.onboarding_invites where id=p_invite_id and school_id=school and auth_user_id=caller for update;
 if not found or i.state<>'sent' or i.expires_at<=cur_time or i.email is distinct from em then
  raise exception 'Invitation unavailable' using errcode='42501';
 end if;
 perform 1 from public.school_memberships where school_id=i.school_id and user_id=i.actor_id and role='owner' and active for share;
 if not found then raise exception 'Invitation unavailable' using errcode='42501'; end if;
 if i.kind='student' then
   perform 1 from public.school_students s join schools_private.student_contact_details c
     on c.school_id=s.school_id and c.student_id=s.id
   where s.school_id=i.school_id and s.id=i.student_id and (s.user_id is null or s.user_id=caller)
     and lower(btrim(c.contact_email))=em for update of s for share of c;
   if not found or exists(select 1 from public.school_students s where s.school_id=i.school_id and s.user_id=caller and s.id<>i.student_id) then
     raise exception 'Invitation unavailable' using errcode='42501';
   end if;
   update public.school_students s set user_id=caller where s.school_id=i.school_id and s.id=i.student_id and s.user_id is null;
 end if;
 -- Do not silently grant a second role or reactivate an account added since approval.
 if exists(select 1 from schools_private.recruitment_hires h where h.invite_id=i.id and h.school_id=i.school_id) then
   lock table public.school_memberships in share row exclusive mode;
   perform 1 from schools_private.recruitment_hires h join schools_private.recruitment_applications a
     on a.school_id=h.school_id and a.id=h.application_id
     where h.invite_id=i.id and a.status in ('received','reviewing','interview') for update of a;
   if not found or exists(select 1 from public.school_memberships m where m.school_id=i.school_id and m.user_id=caller) then
     raise exception 'Invitation needs owner review.' using errcode='42501';
   end if;
 end if;
 insert into public.school_memberships(school_id,user_id,role,active) values(i.school_id,caller,i.role,true)
 on conflict(school_id,user_id,role) do nothing;
 if not found then
   select active into existing_active from public.school_memberships where school_id=i.school_id and user_id=caller and role=i.role for share;
   if not coalesce(existing_active,false) then raise exception 'Invitation unavailable' using errcode='42501'; end if;
 end if;
 if i.kind='guardian' then
   perform 1 from public.school_students s where s.school_id=i.school_id and s.id=i.student_id
    and s.user_id is distinct from caller for share;
   if not found then raise exception 'Invitation unavailable' using errcode='42501'; end if;
   insert into schools_private.guardians(school_id,student_id,guardian_user_id,verified_at)
    values(i.school_id,i.student_id,caller,cur_time)
    on conflict(school_id,guardian_user_id,student_id) do nothing;
 end if;
 update schools_private.onboarding_invites set state='accepted',accepted_at=cur_time,email=null where id=i.id;
 perform schools_private.log_write(i.school_id,'onboarding_invite.accepted',i.id);
 return jsonb_build_object('school_id',i.school_id,'role',i.role,'accepted_at',cur_time);
end
$f$;



create function schools_private.close_recruitment_on_hire_acceptance()
returns trigger language plpgsql security definer set search_path='' as $$
declare target_application uuid;
begin
 if old.state='sent' and new.state='accepted' and new.kind='staff' and exists(
  select 1 from public.school_memberships m where m.school_id=new.school_id and m.user_id=new.auth_user_id and m.role=new.role and m.active
 ) then
  select h.application_id into target_application from schools_private.recruitment_hires h where h.school_id=new.school_id and h.invite_id=new.id;
  if found then
   update schools_private.recruitment_applications a set status='closed',updated_at=clock_timestamp()
    where a.school_id=new.school_id and a.id=target_application and a.status<>'closed';
   perform schools_private.log_write(new.school_id,'recruitment.hire_activated',target_application);
  end if;
 end if;
 return new;
end $$;
revoke all on function schools_private.close_recruitment_on_hire_acceptance() from public,anon,authenticated,service_role;
create trigger recruitment_hire_activated after update of state on schools_private.onboarding_invites
 for each row execute function schools_private.close_recruitment_on_hire_acceptance();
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
    exists(select 1 from schools_private.recruitment_cvs d where d.school_id=r.school_id and d.application_id=r.id) cv_available,
    (select case when i.state in ('sent','reserved') and i.expires_at<=now() then 'review' else i.state end
     from schools_private.recruitment_hires h join schools_private.onboarding_invites i on i.id=h.invite_id
     where h.school_id=r.school_id and h.application_id=r.id) hire_state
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
