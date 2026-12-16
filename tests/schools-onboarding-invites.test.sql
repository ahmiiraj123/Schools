\set ON_ERROR_STOP on
create role anon;
create role authenticated;
create role service_role;
create schema auth;
create schema schools_private;
grant usage on schema schools_private to authenticated,service_role;
create function auth.uid() returns uuid language sql stable
as $$select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid$$;
create function auth.jwt() returns jsonb language sql stable
as $$select jsonb_build_object('aal',current_setting('request.jwt.claim.aal',true))$$;
create table auth.users(id uuid primary key,email text unique,email_confirmed_at timestamptz);
create table public.schools(id uuid primary key,name text,status text);
create type public.school_role as enum('owner','principal','vice_principal','administrator','receptionist','accountant','hr_manager',
 'teacher','librarian','transport_manager','driver','exam_officer','support_staff','nurse','parent','student');
create table public.school_memberships(school_id uuid,user_id uuid,role public.school_role,active boolean,primary key(school_id,user_id,role));
create table public.school_students(school_id uuid,id uuid,user_id uuid,primary key(school_id,id),unique(school_id,user_id));
create table schools_private.student_contact_details(school_id uuid,student_id uuid,contact_email text,primary key(school_id,student_id));
create table schools_private.audit_log(school_id uuid not null,actor_id uuid not null,action text not null,target_id uuid not null);
create function schools_private.log_write(t uuid,a text,target uuid) returns void language sql set search_path='' as $$
insert into schools_private.audit_log(school_id,actor_id,action,target_id) values(t,auth.uid(),a,target)
$$;
create function schools_private.has_role(tenant uuid,roles public.school_role[] default null)
returns boolean language sql stable security definer set search_path='' as $$
select exists(select 1 from public.school_memberships m join public.schools s on s.id=m.school_id
where m.school_id=tenant and m.user_id=(select auth.uid()) and m.active and s.status='active' and (roles is null or m.role=any(roles)))
$$;
insert into public.schools values
('10000000-0000-0000-0000-000000000001','One','active'),('10000000-0000-0000-0000-000000000002','Two','active');
insert into auth.users values
('20000000-0000-0000-0000-000000000001','owner@example.invalid',now()),
('20000000-0000-0000-0000-000000000002','student@example.invalid',null),
('20000000-0000-0000-0000-000000000003','staff@example.invalid',now());
insert into public.school_memberships values
('10000000-0000-0000-0000-000000000001','20000000-0000-0000-0000-000000000001','owner',true),
('10000000-0000-0000-0000-000000000002','20000000-0000-0000-0000-000000000003','teacher',true);
insert into public.school_students values
('10000000-0000-0000-0000-000000000001','30000000-0000-0000-0000-000000000001',null),
('10000000-0000-0000-0000-000000000002','30000000-0000-0000-0000-000000000001',null);
insert into schools_private.student_contact_details values
('10000000-0000-0000-0000-000000000001','30000000-0000-0000-0000-000000000001','Student@example.invalid'),
('10000000-0000-0000-0000-000000000002','30000000-0000-0000-0000-000000000001','other@example.invalid');

\ir ../supabase/migrations/20261216130000_schools_onboarding_invites.sql

begin;
set local role authenticated;
do $$
declare tenant uuid:='10000000-0000-0000-0000-000000000001'; other uuid:='10000000-0000-0000-0000-000000000002'; owner_id uuid:='20000000-0000-0000-0000-000000000001';
begin
 perform set_config('request.jwt.claim.sub',owner_id::text,true);
 perform set_config('request.jwt.claim.aal','aal1',true);
 begin perform public.schools_onboarding_invite_actor(tenant);
 raise exception 'Owner bypassed MFA'; exception when insufficient_privilege then null; end;
 perform set_config('request.jwt.claim.aal','aal2',true);
 if public.schools_onboarding_invite_actor(tenant) is distinct from owner_id then raise exception 'No verified actor'; end if;
 begin perform public.schools_onboarding_invite_actor(other);
 raise exception 'Owner crossed tenant'; exception when insufficient_privilege then null; end;
 begin perform public.schools_onboarding_invite_reserve(owner_id,tenant,'staff','staff@example.invalid','teacher',null);
 raise exception 'Private service RPC accessible to browser'; exception when insufficient_privilege then null; end;
end $$;
set local role service_role;
do $$
declare tenant uuid:='10000000-0000-0000-0000-000000000001'; other uuid:='10000000-0000-0000-0000-000000000002'; owner_id uuid:='20000000-0000-0000-0000-000000000001';
 student uuid:='30000000-0000-0000-0000-000000000001'; student_user uuid:='20000000-0000-0000-0000-000000000002'; q jsonb;
begin
 if public.schools_onboarding_invite_reserve(owner_id,other,'student','other@example.invalid','student',student)->>'code' is distinct from 'not_authorized' then raise exception 'Wrong tenant'; end if;
 if public.schools_onboarding_invite_reserve(owner_id,tenant,'student','different@example.invalid','student',student)->>'code' is distinct from 'invalid_request' then raise exception 'Wrong student email'; end if;
 if public.schools_onboarding_invite_reserve(owner_id,tenant,'staff','staff@example.invalid','owner',null)->>'code' is distinct from 'invalid_request' then raise exception 'Owner privilege escalation'; end if;
 q:=public.schools_onboarding_invite_reserve(owner_id,tenant,'staff','new@example.invalid','teacher',null);
 if q->>'mail_kind' is distinct from 'new' then raise exception 'Unregistered branch not detected'; end if;
 perform set_config('fixture.review_invite',q->>'invite_id',true);
 if public.schools_onboarding_invite_finish((q->>'invite_id')::uuid,null,false) then raise exception 'Ambiguous delivery finalized'; end if;
 q:=public.schools_onboarding_invite_reserve(owner_id,tenant,'student','Student@example.invalid','student',student);
 if q->>'mail_kind' is distinct from 'existing' then raise exception 'Existing branch not detected'; end if;
 perform set_config('fixture.student_invite',q->>'invite_id',true);
 if public.schools_onboarding_invite_finish((q->>'invite_id')::uuid,null,true) is distinct from true then raise exception 'Provider confirmation not saved'; end if;
 if public.schools_onboarding_invite_reserve(owner_id,tenant,'student','student@example.invalid','student',student)->>'code' is distinct from 'invite_in_progress' then raise exception 'Duplicate sends not blocked'; end if;
 q:=public.schools_onboarding_invite_reserve(owner_id,tenant,'staff','staff@example.invalid','teacher',null);
 perform set_config('fixture.staff_invite',q->>'invite_id',true);
 if public.schools_onboarding_invite_finish((q->>'invite_id')::uuid,null,true) is distinct from true then raise exception 'Staff confirmation not saved'; end if;
end $$;
reset role;
do $$begin
 if (select count(*) from public.school_memberships)<>2 or exists(select 1 from public.school_students where user_id is not null)
 then raise exception 'Rights granted before acceptance'; end if;
end $$;
set local role authenticated;
do $$
declare sid uuid:=current_setting('fixture.student_invite')::uuid; staff uuid:=current_setting('fixture.staff_invite')::uuid; j jsonb;
 tenant uuid:='10000000-0000-0000-0000-000000000001'; review_id uuid:=current_setting('fixture.review_invite')::uuid;
begin
 if (select status from public.schools_list_onboarding_invites(tenant) where invite_id=review_id) is distinct from 'review'
    or public.schools_revoke_onboarding_invite(tenant,review_id) is distinct from true
 then raise exception 'Owner could not list or revoke review'; end if;
 perform set_config('request.jwt.claim.sub','20000000-0000-0000-0000-000000000002',true);
 begin perform public.schools_revoke_onboarding_invite(tenant,sid);
 raise exception 'Invitee can revoke another acceptance'; exception when insufficient_privilege then null; end;
 if exists(select 1 from public.schools_my_onboarding_invites()) then raise exception 'Unverified email could list'; end if;
 begin perform public.schools_accept_onboarding_invite(sid);
 raise exception 'Unverified email accepted'; exception when insufficient_privilege then null; end;
 perform set_config('request.jwt.claim.sub','20000000-0000-0000-0000-000000000003',true);
 begin perform public.schools_accept_onboarding_invite(sid);
 raise exception 'Wrong identity accepted'; exception when insufficient_privilege then null; end;
 select to_jsonb(x) into j from public.schools_my_onboarding_invites() x;
 if j->>'invite_id' is distinct from staff::text or
   (select array_agg(key order by key) from jsonb_object_keys(j) key) is distinct from array['expires_at','invite_id','kind','role','school_id','school_name'] then raise exception 'Unscoped or nonredacted invitation'; end if;
 if public.schools_accept_onboarding_invite(staff)->>'role' is distinct from 'teacher' then raise exception 'Staff acceptance failed'; end if;
end $$;
reset role;
update auth.users set email_confirmed_at=now() where id='20000000-0000-0000-0000-000000000002';
update schools_private.student_contact_details set contact_email='changed@example.invalid' where school_id='10000000-0000-0000-0000-000000000001';
set local role authenticated;
select set_config('request.jwt.claim.sub','20000000-0000-0000-0000-000000000002',true);
do $$begin
 begin perform public.schools_accept_onboarding_invite(current_setting('fixture.student_invite')::uuid);
 raise exception 'Changed student destination not enforced'; exception when insufficient_privilege then null; end;
end $$;
reset role;
update schools_private.student_contact_details set contact_email='student@example.invalid' where school_id='10000000-0000-0000-0000-000000000001';
set local role authenticated;
do $$declare sid uuid:=current_setting('fixture.student_invite')::uuid; j jsonb;
begin
 j:=public.schools_accept_onboarding_invite(sid);
 if j->>'role' is distinct from 'student' or j->>'school_id' is distinct from '10000000-0000-0000-0000-000000000001' then raise exception 'Student consent failed'; end if;
 begin perform public.schools_accept_onboarding_invite(sid);
 raise exception 'Invitation replay'; exception when insufficient_privilege then null; end;
end $$;
reset role;
do $$begin
 if (select count(*) from public.school_students where user_id='20000000-0000-0000-0000-000000000002' and school_id='10000000-0000-0000-0000-000000000001')<>1 or
   exists(select 1 from public.school_students where user_id is not null and school_id='10000000-0000-0000-0000-000000000002')
 then raise exception 'Student linked incorrectly'; end if;
 if (select count(*) from public.school_memberships)<>4 or (select count(*) from schools_private.onboarding_invites where state='accepted' and email is null)<>2 then
   raise exception 'Unexpected membership count or exposed accepted email';
 end if;
end $$;
rollback;
