\set ON_ERROR_STOP on
create role anon;
create role authenticated;
create role service_role;
create schema auth;
create schema schools_private;
grant usage on schema schools_private to authenticated;
create function auth.uid() returns uuid language sql stable
as $$select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid$$;
create function auth.jwt() returns jsonb language sql stable
as $$select jsonb_build_object('aal',current_setting('request.jwt.claim.aal',true))$$;
create table schools_private.platform_operators(user_id uuid primary key);
create function schools_private.operator() returns boolean
language sql stable security definer set search_path='' as $$
select coalesce(auth.jwt()->>'aal','')='aal2' and exists(
select 1 from schools_private.platform_operators where user_id=auth.uid());
$$;
create table public.schools(id uuid primary key,name text,slug text,status text,created_at timestamptz);
create table public.school_memberships(school_id uuid,user_id uuid,role text,active boolean);
create table public.school_students(school_id uuid,id uuid,display_name text);
create table schools_private.audit_log(id bigint primary key, school_id uuid, actor_id uuid,
 action text,target_id uuid,occurred_at timestamptz,subject_user_id uuid);
alter table public.schools enable row level security;
alter table public.school_memberships enable row level security;
alter table public.school_students enable row level security;
insert into schools_private.platform_operators values ('10000000-0000-0000-0000-000000000001');
insert into public.schools
select ('00000000-0000-0000-0000-' || lpad(n::text,12,'0'))::uuid,
 'Example '||n, 'example-'||n,
 case n%3 when 0 then 'active' when 1 then 'pending' else 'suspended' end,
 timestamptz '2026-01-01' + make_interval(days => n)
from generate_series(1,53) n;
insert into public.school_memberships values
('00000000-0000-0000-0000-000000000053','20000000-0000-0000-0000-000000000001','owner',true),
('00000000-0000-0000-0000-000000000053','20000000-0000-0000-0000-000000000001','teacher',true),
('00000000-0000-0000-0000-000000000053','20000000-0000-0000-0000-000000000002','parent',true),
('00000000-0000-0000-0000-000000000053','20000000-0000-0000-0000-000000000003','teacher',false);
insert into public.school_students values
('00000000-0000-0000-0000-000000000053','30000000-0000-0000-0000-000000000001','Never expose this fixture name'),
('00000000-0000-0000-0000-000000000052','30000000-0000-0000-0000-000000000002','Never expose this either');
insert into schools_private.audit_log
select n,
 case when n<55 then '00000000-0000-0000-0000-000000000053'::uuid else '00000000-0000-0000-0000-000000000052'::uuid end,
 '20000000-0000-0000-0000-000000000001',case n when 58 then 'student.enroll' when 57 then 'document.metadata.export' else 'school.create' end,
 '30000000-0000-0000-0000-000000000001',timestamptz '2026-01-01','30000000-0000-0000-0000-000000000001'
from generate_series(1,58) n;
update schools_private.audit_log set action='platform.membership.teacher.activate' where id=56;
update schools_private.audit_log set action='platform.membership.teacher.deactivate' where id=55;
update schools_private.audit_log set action='platform.owner.assign_first' where id=54;
update schools_private.audit_log set action='platform.membership.parent.activate' where id=57;

\ir ../supabase/migrations/20261216004000_super_admin_overview.sql

begin;
do $$begin
 if (select count(*) from pg_proc p join pg_namespace n on n.oid=p.pronamespace
 where n.nspname='public' and p.proname in ('schools_super_admin_overview','schools_super_admin_activity') and not p.prosecdef)
 is distinct from 2 then raise exception 'Public wrapper not SECURITY INVOKER'; end if;
 if (select count(*) from pg_proc p join pg_namespace n on n.oid=p.pronamespace
 where n.nspname='schools_private' and p.proname in ('super_admin_overview','super_admin_activity') and p.prosecdef)
 is distinct from 2 then raise exception 'Private implementation not SECURITY DEFINER'; end if;
end $$;
set local role anon;
do $$begin
 begin perform public.schools_super_admin_overview();
 raise exception 'Anonymous overview'; exception when insufficient_privilege then null; end;
 begin perform public.schools_super_admin_activity();
 raise exception 'Anonymous activity'; exception when insufficient_privilege then null; end;
end $$;
set local role authenticated;
do $$
declare j jsonb; a jsonb; selected uuid := '00000000-0000-0000-0000-000000000053';
begin
 perform set_config('request.jwt.claim.sub','20000000-0000-0000-0000-000000000001',true);
 perform set_config('request.jwt.claim.aal','aal2',true);
 begin perform public.schools_super_admin_overview();
 raise exception 'Ordinary school owner can cross tenants'; exception when insufficient_privilege then null; end;
 begin perform schools_private.super_admin_overview();
 raise exception 'Private direct invocation bypassed the platform role'; exception when insufficient_privilege then null; end;
 begin perform schools_private.super_admin_activity(selected,1,0);
 raise exception 'Private direct invocation bypassed the activity role'; exception when insufficient_privilege then null; end;
 begin perform public.schools_super_admin_activity(selected);
 raise exception 'Ordinary school owner can read activity'; exception when insufficient_privilege then null; end;
 perform set_config('request.jwt.claim.sub','10000000-0000-0000-0000-000000000001',true);
 perform set_config('request.jwt.claim.aal','aal1',true);
 begin perform public.schools_super_admin_overview();
 raise exception 'MFA bypass'; exception when insufficient_privilege then null; end;
 begin perform public.schools_super_admin_activity();
 raise exception 'Audit MFA bypass'; exception when insufficient_privilege then null; end;
 perform set_config('request.jwt.claim.aal','aal2',true);
 j:=public.schools_super_admin_overview();
 if j->>'total_count' is distinct from '53' or j->>'returned_count' is distinct from '50'
    or j#>>'{totals,active}' is distinct from '17' or j#>>'{totals,pending}' is distinct from '18'
    or j#>>'{totals,suspended}' is distinct from '18'
    or jsonb_array_length(j->'schools') is distinct from 50
    or j#>>'{schools,0,id}' is distinct from selected::text
    or j#>>'{schools,0,active_staff}' is distinct from '1'
    or j#>>'{schools,0,student_count}' is distinct from '1'
    or j::text like '%Never expose%'
 then raise exception 'Unexpected overview shape, total or scoped counts'; end if;
 select to_jsonb(row) into a from public.schools_super_admin_activity(null,1,0) row;
 if a->>'id' is distinct from '56' or a->>'action' is distinct from 'platform.staff.activate' or
    (select action from public.schools_super_admin_activity(null,1,1)) is distinct from 'platform.staff.deactivate' or
    (select action from public.schools_super_admin_activity(null,1,2)) is distinct from 'platform.owner.assign_first' or (select array_agg(key order by key) from jsonb_object_keys(a) key)
    is distinct from array['action','id','occurred_at','school_id','school_name']
 then raise exception 'Unexpected audit shape or allowlist'; end if;
 if (select count(*) from public.schools_super_admin_activity(selected,51,0))<>51
    or (select id from public.schools_super_admin_activity(selected,1,50))<>4
 then raise exception 'Paginated/filter audit mismatch'; end if;
 if (select count(*) from public.schools_super_admin_activity(null,1000,0))<>56
 then raise exception 'Audit included non-operational actions'; end if;
end $$;
rollback;
