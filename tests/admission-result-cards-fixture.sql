create role anon;
create role authenticated;
create role service_role;
create schema auth;
create schema storage;
create schema schools_private;
grant usage on schema schools_private to authenticated,service_role;
grant usage on schema storage to authenticated,anon;
create function auth.uid() returns uuid language sql stable
as $$select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid$$;
create function auth.jwt() returns jsonb language sql stable
as $$select jsonb_build_object('aal',current_setting('request.jwt.claim.aal',true))$$;
create type public.school_role as enum('owner','administrator');
create table public.schools(id uuid primary key,status text);
create table public.school_memberships(school_id uuid,user_id uuid,role public.school_role,active bool);
create table public.school_branches(school_id uuid,id uuid,primary key(school_id,id));
create table public.school_admissions(school_id uuid,id uuid,branch_id uuid,primary key(school_id,id));
create table schools_private.audit_log(school_id uuid,actor_id uuid,action text,target_id uuid);
create table storage.buckets(id text primary key,name text,public bool,file_size_limit bigint,allowed_mime_types text[]);
create table storage.objects(bucket_id text,name text,metadata jsonb);
alter table storage.objects enable row level security;
create policy deliberately_broad_policy on storage.objects to authenticated,anon using (true) with check (true);
grant select,insert,delete on storage.objects to authenticated,anon;
create function schools_private.has_role(t uuid,r public.school_role[]) returns boolean
language sql stable security definer set search_path='' as $$
select exists(select 1 from public.school_memberships m join public.schools s on s.id=m.school_id
 where m.school_id=t and m.user_id=auth.uid() and m.active and s.status='active' and m.role=any(r))
$$;
insert into public.schools values
('10000000-0000-0000-0000-000000000001','active'),('10000000-0000-0000-0000-000000000002','active');
insert into public.school_branches values
('10000000-0000-0000-0000-000000000001','20000000-0000-0000-0000-000000000001'),
('10000000-0000-0000-0000-000000000001','20000000-0000-0000-0000-000000000002'),
('10000000-0000-0000-0000-000000000002','20000000-0000-0000-0000-000000000001');
insert into public.school_admissions values
('10000000-0000-0000-0000-000000000001','30000000-0000-0000-0000-000000000001','20000000-0000-0000-0000-000000000001'),
('10000000-0000-0000-0000-000000000001','30000000-0000-0000-0000-000000000002','20000000-0000-0000-0000-000000000002'),
('10000000-0000-0000-0000-000000000002','30000000-0000-0000-0000-000000000001','20000000-0000-0000-0000-000000000001');
insert into public.school_memberships values
('10000000-0000-0000-0000-000000000001','40000000-0000-0000-0000-000000000001','owner',true),
('10000000-0000-0000-0000-000000000001','40000000-0000-0000-0000-000000000002','administrator',true);
insert into storage.objects values ('unrelated-bucket','policy.pdf','{}');
