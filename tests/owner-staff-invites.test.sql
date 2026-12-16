\set ON_ERROR_STOP on
create role anon;
create role authenticated;
create role service_role;
create schema auth;
create schema extensions;
create extension pgcrypto with schema extensions;
create schema schools_private;
grant usage on schema schools_private to authenticated,service_role;
create function auth.uid() returns uuid language sql stable
as $$select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid$$;
create function auth.jwt() returns jsonb language sql stable
as $$select jsonb_build_object('aal',current_setting('request.jwt.claim.aal',true))$$;
create table auth.users(id uuid primary key,email text unique,email_confirmed_at timestamptz);
create table public.schools(id uuid primary key,status text);
create type public.school_role as enum('owner','principal','vice_principal','administrator','receptionist','accountant','hr_manager',
 'teacher','librarian','transport_manager','driver','exam_officer','support_staff','nurse','parent','student');
create table public.school_memberships(school_id uuid,user_id uuid,role public.school_role,active boolean,primary key(school_id,user_id,role));
create table schools_private.audit_log(school_id uuid not null,actor_id uuid not null,action text not null,target_id uuid not null);
create function schools_private.log_write(t uuid,a text,target uuid) returns void language sql set search_path='' as $$
insert into schools_private.audit_log(school_id,actor_id,action,target_id) values (t,auth.uid(),a,target)
$$;
create function schools_private.has_role(tenant uuid,roles public.school_role[] default null)
returns boolean language sql stable security definer set search_path='' as $$
select exists(select 1 from public.school_memberships m join public.schools s on s.id=m.school_id
where m.school_id=tenant and m.user_id=(select auth.uid()) and m.active and s.status='active' and (roles is null or m.role=any(roles)))
$$;
insert into public.schools values
('10000000-0000-0000-0000-000000000001','active'),('10000000-0000-0000-0000-000000000002','active');
insert into auth.users values
('20000000-0000-0000-0000-000000000001','owner@example.invalid',now()),
('20000000-0000-0000-0000-000000000002','target@example.invalid',null),
('20000000-0000-0000-0000-000000000003','wrong@example.invalid',now()),
('20000000-0000-0000-0000-000000000004','blocked@example.invalid',now()),
('20000000-0000-0000-0000-000000000005','revoked@example.invalid',now()),
('20000000-0000-0000-0000-000000000006','expired@example.invalid',now());
insert into public.school_memberships values
('10000000-0000-0000-0000-000000000001','20000000-0000-0000-0000-000000000001','owner',true),
('10000000-0000-0000-0000-000000000001','20000000-0000-0000-0000-000000000004','teacher',false),
('10000000-0000-0000-0000-000000000002','20000000-0000-0000-0000-000000000002','teacher',true);
\ir ../supabase/migrations/20261216010000_owner_staff_invites.sql

begin;
set local role authenticated;
do $$
declare tenant uuid:='10000000-0000-0000-0000-000000000001'; other uuid:='10000000-0000-0000-0000-000000000002'; owner_id uuid:='20000000-0000-0000-0000-000000000001';
begin
 perform set_config('request.jwt.claim.sub',owner_id::text,true);
 perform set_config('request.jwt.claim.aal','aal1',true);
 begin perform public.schools_assert_staff_inviter(tenant);
 raise exception 'Owner bypassed MFA'; exception when insufficient_privilege then null; end;
 perform set_config('request.jwt.claim.aal','aal2',true);
 if public.schools_assert_staff_inviter(tenant) is distinct from owner_id then raise exception 'No verified actor'; end if;
 begin perform public.schools_assert_staff_inviter(other);
 raise exception 'Owner crossed tenant'; exception when insufficient_privilege then null; end;
 begin perform public.schools_prepare_staff_invite(owner_id,tenant,'target@example.invalid','teacher');
 raise exception 'Raw token visible to owner browser'; exception when insufficient_privilege then null; end;
end $$;

set local role service_role;
do $$
declare tenant uuid:='10000000-0000-0000-0000-000000000001'; other uuid:='10000000-0000-0000-0000-000000000002'; owner_id uuid:='20000000-0000-0000-0000-000000000001';
 i jsonb; role_value public.school_role;
begin
 begin perform public.schools_prepare_staff_invite(owner_id,other,'target@example.invalid','teacher');
 raise exception 'Foreign school prep'; exception when insufficient_privilege then null; end;
 foreach role_value in array array['owner','parent','student']::public.school_role[] loop
   begin perform public.schools_prepare_staff_invite(owner_id,tenant,'target@example.invalid',role_value);
   raise exception 'Forbidden role'; exception when invalid_parameter_value then null; end;
 end loop;
 i:=public.schools_prepare_staff_invite(owner_id,tenant,'Target@Example.Invalid','teacher');
 if i->>'token' !~ '^[0-9a-f]{64}$' then raise exception 'Malformed invitation'; end if;
 perform set_config('fixture.invite',i->>'token',true);
 i:=public.schools_prepare_staff_invite(owner_id,tenant,'blocked@example.invalid','teacher');
 perform set_config('fixture.inactive',i->>'token',true);
 i:=public.schools_prepare_staff_invite(owner_id,tenant,'revoked@example.invalid','teacher');
 perform set_config('fixture.revoke',i->>'invite_id',true);
 perform set_config('fixture.revoke_token',i->>'token',true);
 i:=public.schools_prepare_staff_invite(owner_id,tenant,'expired@example.invalid','teacher');
 perform set_config('fixture.expired_id',i->>'invite_id',true);
 perform set_config('fixture.expired_token',i->>'token',true);
end $$;

reset role;
update schools_private.staff_invites set created_at=now()-interval '2 days',expires_at=now()-interval '1 day'
 where id=current_setting('fixture.expired_id')::uuid;
do $$begin
 if exists(select 1 from public.school_memberships where school_id='10000000-0000-0000-0000-000000000001'
 and user_id='20000000-0000-0000-0000-000000000002') then raise exception 'Membership granted before acceptance'; end if;
end $$;
set local role authenticated;
do $$
declare tenant uuid:='10000000-0000-0000-0000-000000000001'; row_data jsonb;
begin
 select to_jsonb(row_item) into row_data from public.schools_list_staff_invites(tenant,1,0) row_item;
 if row_data->>'status' is distinct from 'pending' or
    (select array_agg(key order by key) from jsonb_object_keys(row_data) key) is distinct from
     array['created_at','expires_at','invite_id','role','status'] then raise exception 'Unexpected invitation data exposed'; end if;
 if public.schools_revoke_staff_invite(tenant,current_setting('fixture.revoke')::uuid) is distinct from true then raise exception 'Could not revoke pending invite'; end if;
 perform set_config('request.jwt.claim.sub','20000000-0000-0000-0000-000000000005',true);
 begin perform public.schools_accept_staff_invite(current_setting('fixture.revoke_token'));
 raise exception 'Revoked invite accepted'; exception when insufficient_privilege then null; end;
 perform set_config('request.jwt.claim.sub','20000000-0000-0000-0000-000000000006',true);
 begin perform public.schools_accept_staff_invite(current_setting('fixture.expired_token'));
 raise exception 'Expired invite accepted'; exception when insufficient_privilege then null; end;
 perform set_config('request.jwt.claim.sub','20000000-0000-0000-0000-000000000003',true);
 begin perform public.schools_accept_staff_invite(current_setting('fixture.invite'));
 raise exception 'Wrong identity accepted'; exception when insufficient_privilege then null; end;
 perform set_config('request.jwt.claim.sub','20000000-0000-0000-0000-000000000004',true);
 begin perform public.schools_accept_staff_invite(current_setting('fixture.inactive'));
 raise exception 'Inactive staff reactivated'; exception when insufficient_privilege then null; end;
 perform set_config('request.jwt.claim.sub','20000000-0000-0000-0000-000000000002',true);
 begin perform public.schools_accept_staff_invite(current_setting('fixture.invite'));
 raise exception 'Unverified email accepted'; exception when insufficient_privilege then null; end;
end $$;
reset role;
update auth.users set email_confirmed_at=now() where id='20000000-0000-0000-0000-000000000002';
set local role authenticated;
do $$declare accepted jsonb;
begin
 accepted:=public.schools_accept_staff_invite(current_setting('fixture.invite'));
 if accepted->>'role' is distinct from 'teacher' or accepted->>'school_id' is distinct from '10000000-0000-0000-0000-000000000001'
 then raise exception 'Wrong role or school'; end if;
 begin perform public.schools_accept_staff_invite(current_setting('fixture.invite'));
 raise exception 'Token replay'; exception when insufficient_privilege then null; end;
end $$;
reset role;
do $$begin
 if (select count(*) from public.school_memberships where user_id='20000000-0000-0000-0000-000000000002' and role='teacher' and active)<>2
 then raise exception 'Incorrect tenant membership'; end if;
 if (select count(*) from schools_private.staff_invites where email_normalized is null)<>2
 then raise exception 'Email retained for completed/revoked invitations'; end if;
 if (select count(*) from schools_private.audit_log where action='staff_invite.accepted')<>1 then raise exception 'Acceptance audit erroneous'; end if;
end $$;
rollback;
