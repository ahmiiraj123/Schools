begin;
create table schools_private.onboarding_invites (
 id uuid primary key default gen_random_uuid(),
 school_id uuid not null references public.schools(id),
 actor_id uuid not null,
 auth_user_id uuid,
 email text,
 kind text not null check(kind in ('staff','student')),
 role public.school_role not null,
 student_id uuid,
 state text not null default 'reserved' check(state in ('reserved','sent','review','accepted','revoked')),
 created_at timestamptz not null default now(),
 expires_at timestamptz not null default now()+interval '24 hours',
 accepted_at timestamptz,
 foreign key(school_id,student_id) references public.school_students(school_id,id),
 check ((kind='student' and student_id is not null and role='student') or
       (kind='staff' and student_id is null and role in ('principal','vice_principal','administrator','receptionist','accountant','hr_manager','teacher','librarian','transport_manager','driver','exam_officer','support_staff','nurse')))
);
create index onboarding_invites_tenant_timeline on schools_private.onboarding_invites(school_id,created_at desc);
create index onboarding_invites_recipient on schools_private.onboarding_invites(auth_user_id,expires_at) where state='sent';
alter table schools_private.onboarding_invites enable row level security;
revoke all on schools_private.onboarding_invites from public,anon,authenticated,service_role;

create function schools_private.onboarding_actor(p_school_id uuid)
returns uuid language plpgsql stable security definer set search_path='' as $f$
begin
 if (select auth.jwt()->>'aal') is distinct from 'aal2'
   or not coalesce(schools_private.has_role(p_school_id,array['owner']::public.school_role[]),false) then
   raise exception 'School owner verification required' using errcode='42501';
 end if;
 return auth.uid();
end
$f$;
create function schools_private.onboarding_reserve(p_actor_id uuid,p_school_id uuid,p_kind text,p_email text,
 p_role public.school_role,p_student_id uuid)
returns jsonb language plpgsql security definer set search_path='' as $f$
declare em text:=lower(btrim(p_email)); dest uuid; aid uuid; mail_kind text;
begin
 if em is null or char_length(em)>254 or em!~'^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$'
    or em~'[[:cntrl:]]' or p_kind is null or p_kind not in ('staff','student')
    or (p_kind='staff' and (p_student_id is not null or p_role is null or p_role not in
      ('principal','vice_principal','administrator','receptionist','accountant','hr_manager','teacher','librarian','transport_manager','driver','exam_officer','support_staff','nurse')))
    or (p_kind='student' and (p_student_id is null or p_role is distinct from 'student')) then
   return jsonb_build_object('code','invalid_request');
 end if;
 perform 1 from public.schools where id=p_school_id and status='active' for update;
 if not found then return jsonb_build_object('code','not_authorized'); end if;
 perform 1 from public.school_memberships where school_id=p_school_id and user_id=p_actor_id and role='owner' and active for share;
 if not found then return jsonb_build_object('code','not_authorized'); end if;
 if p_kind='student' then
   perform 1 from public.school_students s join schools_private.student_contact_details c
     on c.school_id=s.school_id and c.student_id=s.id
   where s.school_id=p_school_id and s.id=p_student_id and s.user_id is null and lower(btrim(c.contact_email))=em
   for share of s,c;
   if not found then return jsonb_build_object('code','invalid_request'); end if;
 end if;
 if (select count(*) from schools_private.onboarding_invites where school_id=p_school_id and created_at>now()-interval '1 hour')>=20 then
   return jsonb_build_object('code','invite_in_progress');
 end if;
 update schools_private.onboarding_invites set email=null where school_id=p_school_id and expires_at<=now() and email is not null;
 if exists(select 1 from schools_private.onboarding_invites i where i.school_id=p_school_id
   and (i.email=em or (p_student_id is not null and i.student_id=p_student_id)) and i.expires_at>now()
   and i.state in ('reserved','sent','review')) then
   return jsonb_build_object('code','invite_in_progress');
 end if;
 if (select count(*) from auth.users u where lower(btrim(u.email))=em)>1 then
   return jsonb_build_object('code','invite_needs_review');
 end if;
 select u.id into dest from auth.users u where lower(btrim(u.email))=em;
 mail_kind:=case when dest is null then 'new' else 'existing' end;
 insert into schools_private.onboarding_invites(school_id,actor_id,auth_user_id,email,kind,role,student_id)
 values(p_school_id,p_actor_id,dest,em,p_kind,p_role,p_student_id) returning id into aid;
 insert into schools_private.audit_log(school_id,actor_id,action,target_id) values(p_school_id,p_actor_id,'onboarding_invite.prepared',aid);
 return jsonb_build_object('code','reserved','invite_id',aid,'mail_kind',mail_kind);
end
$f$;

create function schools_private.onboarding_finish(p_invite_id uuid,p_auth_user_id uuid,p_provider_submitted boolean)
returns boolean language plpgsql security definer set search_path='' as $f$
declare i schools_private.onboarding_invites; uid uuid;
begin
 select * into i from schools_private.onboarding_invites where id=p_invite_id for update;
 if not found or i.state<>'reserved' or i.expires_at<=now() then return false; end if;
 -- For an existing account the immutable destination ID was set when the invite was reserved.
 uid:=coalesce(i.auth_user_id,p_auth_user_id);
 if p_provider_submitted is distinct from true or uid is null or
    (p_auth_user_id is not null and p_auth_user_id<>uid) or not exists (
      select 1 from auth.users u where u.id=uid and lower(btrim(u.email))=i.email
    ) then
   update schools_private.onboarding_invites set state='review' where id=i.id;
   return false;
 end if;
 update schools_private.onboarding_invites set state='sent',auth_user_id=uid where id=i.id;
 insert into schools_private.audit_log(school_id,actor_id,action,target_id) values(i.school_id,i.actor_id,'onboarding_invite.submitted',i.id);
 return true;
end
$f$;

create function schools_private.my_onboarding_invites()
returns table(invite_id uuid,school_id uuid,school_name text,kind text,role public.school_role,expires_at timestamptz)
language sql stable security definer set search_path='' as $f$
 select i.id,i.school_id,s.name,i.kind,i.role,i.expires_at from schools_private.onboarding_invites i
 join public.schools s on s.id=i.school_id and s.status='active'
 join auth.users u on u.id=i.auth_user_id and u.email_confirmed_at is not null and lower(btrim(u.email))=i.email
 join public.school_memberships owner on owner.school_id=i.school_id and owner.user_id=i.actor_id and owner.role='owner' and owner.active
 where i.auth_user_id=auth.uid() and i.state='sent' and i.expires_at>now()
 order by i.created_at desc,i.id limit 50
$f$;

create function schools_private.accept_onboarding_invite(p_invite_id uuid)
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
 insert into public.school_memberships(school_id,user_id,role,active) values(i.school_id,caller,i.role,true)
 on conflict(school_id,user_id,role) do nothing;
 if not found then
   select active into existing_active from public.school_memberships where school_id=i.school_id and user_id=caller and role=i.role for share;
   if not coalesce(existing_active,false) then raise exception 'Invitation unavailable' using errcode='42501'; end if;
 end if;
 update schools_private.onboarding_invites set state='accepted',accepted_at=cur_time,email=null where id=i.id;
 perform schools_private.log_write(i.school_id,'onboarding_invite.accepted',i.id);
 return jsonb_build_object('school_id',i.school_id,'role',i.role,'accepted_at',cur_time);
end
$f$;

create function public.schools_onboarding_invite_actor(p_school_id uuid)
returns uuid language sql stable security invoker set search_path='' as $f$
select schools_private.onboarding_actor(p_school_id)
$f$;
create function public.schools_onboarding_invite_reserve(p_actor_id uuid,p_school_id uuid,p_kind text,p_email text,p_role public.school_role,p_student_id uuid)
returns jsonb language sql security invoker set search_path='' as $f$
select schools_private.onboarding_reserve(p_actor_id,p_school_id,p_kind,p_email,p_role,p_student_id)
$f$;
create function public.schools_onboarding_invite_finish(p_invite_id uuid,p_auth_user_id uuid,p_provider_submitted boolean)
returns boolean language sql security invoker set search_path='' as $f$
select schools_private.onboarding_finish(p_invite_id,p_auth_user_id,p_provider_submitted)
$f$;
create function public.schools_my_onboarding_invites()
returns table(invite_id uuid,school_id uuid,school_name text,kind text,role public.school_role,expires_at timestamptz)
language sql stable security invoker set search_path='' as $f$
select * from schools_private.my_onboarding_invites()
$f$;
create function public.schools_accept_onboarding_invite(p_invite_id uuid)
returns jsonb language sql security invoker set search_path='' as $f$
select schools_private.accept_onboarding_invite(p_invite_id)
$f$;

revoke all on function schools_private.onboarding_actor(uuid),schools_private.onboarding_reserve(uuid,uuid,text,text,public.school_role,uuid),
 schools_private.onboarding_finish(uuid,uuid,boolean),schools_private.my_onboarding_invites(),schools_private.accept_onboarding_invite(uuid),
 public.schools_onboarding_invite_actor(uuid),public.schools_onboarding_invite_reserve(uuid,uuid,text,text,public.school_role,uuid),
 public.schools_onboarding_invite_finish(uuid,uuid,boolean),public.schools_my_onboarding_invites(),public.schools_accept_onboarding_invite(uuid)
 from public,anon,authenticated,service_role;
grant execute on function schools_private.onboarding_actor(uuid),schools_private.my_onboarding_invites(),schools_private.accept_onboarding_invite(uuid),
 public.schools_onboarding_invite_actor(uuid),public.schools_my_onboarding_invites(),public.schools_accept_onboarding_invite(uuid) to authenticated;
grant execute on function schools_private.onboarding_reserve(uuid,uuid,text,text,public.school_role,uuid),schools_private.onboarding_finish(uuid,uuid,boolean),
 public.schools_onboarding_invite_reserve(uuid,uuid,text,text,public.school_role,uuid),public.schools_onboarding_invite_finish(uuid,uuid,boolean) to service_role;
create function schools_private.revoke_onboarding_invite(p_school_id uuid,p_invite_id uuid)
returns boolean language plpgsql security definer set search_path='' as $f$
begin
 perform schools_private.onboarding_actor(p_school_id);
 update schools_private.onboarding_invites i set state='revoked',email=null
 where i.school_id=p_school_id and i.id=p_invite_id and i.state in ('reserved','sent','review');
 if not found then return false; end if;
 perform schools_private.log_write(p_school_id,'onboarding_invite.revoked',p_invite_id);
 return true;
end
$f$;
create function schools_private.list_onboarding_invites(p_school_id uuid,p_limit integer,p_offset integer)
returns table(invite_id uuid,kind text,role public.school_role,status text,created_at timestamptz,expires_at timestamptz)
language plpgsql stable security definer set search_path='' as $f$
begin
 perform schools_private.onboarding_actor(p_school_id);
 return query select i.id,i.kind,i.role,
   case when i.expires_at<=now() and i.state in ('reserved','sent','review') then 'expired' else i.state end,
   i.created_at,i.expires_at
 from schools_private.onboarding_invites i where i.school_id=p_school_id
 order by i.created_at desc,i.id limit least(50,greatest(1,coalesce(p_limit,25)))
 offset least(10000,greatest(0,coalesce(p_offset,0)));
end
$f$;
create function public.schools_revoke_onboarding_invite(p_school_id uuid,p_invite_id uuid)
returns boolean language sql security invoker set search_path='' as $f$
select schools_private.revoke_onboarding_invite(p_school_id,p_invite_id)
$f$;
create function public.schools_list_onboarding_invites(p_school_id uuid,p_limit integer default 25,p_offset integer default 0)
returns table(invite_id uuid,kind text,role public.school_role,status text,created_at timestamptz,expires_at timestamptz)
language sql stable security invoker set search_path='' as $f$
select * from schools_private.list_onboarding_invites(p_school_id,p_limit,p_offset)
$f$;
revoke all on function schools_private.revoke_onboarding_invite(uuid,uuid),schools_private.list_onboarding_invites(uuid,integer,integer),
 public.schools_revoke_onboarding_invite(uuid,uuid),public.schools_list_onboarding_invites(uuid,integer,integer) from public,anon,authenticated,service_role;
grant execute on function schools_private.revoke_onboarding_invite(uuid,uuid),schools_private.list_onboarding_invites(uuid,integer,integer),
 public.schools_revoke_onboarding_invite(uuid,uuid),public.schools_list_onboarding_invites(uuid,integer,integer) to authenticated;
commit;
