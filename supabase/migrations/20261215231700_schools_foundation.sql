begin;
create schema schools_private;
revoke all on schema schools_private from public;
grant usage on schema schools_private to authenticated;
create type public.school_role as enum ('owner','principal','vice_principal','administrator','receptionist','accountant','hr_manager','teacher','student','parent','librarian','transport_manager','driver','exam_officer','support_staff','nurse');
create table public.schools(
 id uuid primary key default gen_random_uuid(), name text not null check(length(trim(name)) between 1 and 120),
 slug text not null unique check(slug ~ '^[a-z0-9]+(-[a-z0-9]+)*$'),
 status text not null default 'pending' check(status in ('pending','active','suspended')),
 created_at timestamptz not null default now());
create table public.school_branches(
 school_id uuid not null references public.schools(id), id uuid not null default gen_random_uuid(), name text not null,
 primary key(school_id,id), unique(school_id,name));
create table public.school_memberships(
 school_id uuid not null references public.schools(id), user_id uuid not null references auth.users(id) on delete cascade,
 role public.school_role not null, active boolean not null default false, primary key(school_id,user_id,role));
create index school_memberships_user_active on public.school_memberships(user_id,school_id,role) where active;
create table public.school_classes(
 school_id uuid not null, id uuid not null default gen_random_uuid(), branch_id uuid not null, name text not null, academic_year text not null,
 primary key(school_id,id), foreign key(school_id,branch_id) references public.school_branches(school_id,id),
 unique(school_id,branch_id,academic_year,name));
create table public.school_students(
 school_id uuid not null, id uuid not null default gen_random_uuid(), class_id uuid not null, user_id uuid references auth.users(id) on delete set null,
 student_number text not null, display_name text not null,
 primary key(school_id,id), foreign key(school_id,class_id) references public.school_classes(school_id,id),
 unique(school_id,student_number), unique(school_id,user_id));
create index school_students_class on public.school_students(school_id,class_id);
create table schools_private.guardians(
 school_id uuid not null, student_id uuid not null, guardian_user_id uuid not null references auth.users(id) on delete cascade,
 verified_at timestamptz not null, primary key(school_id,guardian_user_id,student_id),
 foreign key(school_id,student_id) references public.school_students(school_id,id) on delete cascade);
create table schools_private.teacher_classes(
 school_id uuid not null, class_id uuid not null, teacher_user_id uuid not null references auth.users(id) on delete cascade,
 primary key(school_id,teacher_user_id,class_id),
 foreign key(school_id,class_id) references public.school_classes(school_id,id) on delete cascade);
create table public.school_admissions(
 school_id uuid not null, id uuid not null default gen_random_uuid(), branch_id uuid not null, applicant_name text not null,
 stage text not null default 'enquiry' check(stage in ('enquiry','applied','interview','approved','rejected','enrolled')),
 created_at timestamptz not null default now(), primary key(school_id,id),
 foreign key(school_id,branch_id) references public.school_branches(school_id,id));
create index school_admissions_stage on public.school_admissions(school_id,stage,created_at desc);
create table public.school_attendance(
 school_id uuid not null, student_id uuid not null, day date not null,
 status text not null check(status in ('present','absent','late','excused')),
 primary key(school_id,student_id,day),
 foreign key(school_id,student_id) references public.school_students(school_id,id));
create index school_attendance_day on public.school_attendance(school_id,day);
create table schools_private.platform_operators(user_id uuid primary key references auth.users(id) on delete cascade);
create function schools_private.has_role(tenant uuid, roles public.school_role[] default null)
returns boolean language sql stable security definer set search_path = ''
as $$ select exists(select 1 from public.school_memberships m join public.schools s on s.id=m.school_id
 where m.school_id=tenant and m.user_id=(select auth.uid()) and m.active and s.status='active' and (roles is null or m.role=any(roles))); $$;
create function schools_private.can_read_student(tenant uuid, student uuid)
returns boolean language sql stable security definer set search_path = ''
as $$ select
 schools_private.has_role(tenant,array['owner','principal','vice_principal','administrator']::public.school_role[])
 or exists(select 1 from public.school_students st where st.school_id=tenant and st.id=student and (
 (schools_private.has_role(tenant,array['student']::public.school_role[]) and st.user_id=(select auth.uid()))
 or (schools_private.has_role(tenant,array['parent']::public.school_role[]) and exists(select 1 from schools_private.guardians g where g.school_id=tenant and g.student_id=student and g.guardian_user_id=(select auth.uid())))
 or (schools_private.has_role(tenant,array['teacher']::public.school_role[]) and exists(select 1 from schools_private.teacher_classes t where t.school_id=tenant and t.class_id=st.class_id and t.teacher_user_id=(select auth.uid())))
 )); $$;
revoke execute on all functions in schema schools_private from public,anon,authenticated;
grant execute on function schools_private.has_role(uuid, public.school_role[]),schools_private.can_read_student(uuid,uuid) to authenticated;
create function public.schools_readiness() returns jsonb language sql immutable security invoker set search_path='' as $$ select '{"schema_version":1}'::jsonb; $$;
revoke execute on function public.schools_readiness() from public,anon,authenticated;
grant execute on function public.schools_readiness() to anon,authenticated;
alter table public.schools enable row level security;
revoke all on table public.schools from anon, authenticated, public;
grant select on table public.schools to authenticated;
alter table public.school_branches enable row level security;
revoke all on table public.school_branches from anon, authenticated, public;
grant select on table public.school_branches to authenticated;
alter table public.school_memberships enable row level security;
revoke all on table public.school_memberships from anon, authenticated, public;
grant select on table public.school_memberships to authenticated;
alter table public.school_classes enable row level security;
revoke all on table public.school_classes from anon, authenticated, public;
grant select on table public.school_classes to authenticated;
alter table public.school_students enable row level security;
revoke all on table public.school_students from anon, authenticated, public;
grant select on table public.school_students to authenticated;
alter table public.school_admissions enable row level security;
revoke all on table public.school_admissions from anon, authenticated, public;
grant select on table public.school_admissions to authenticated;
alter table public.school_attendance enable row level security;
revoke all on table public.school_attendance from anon, authenticated, public;
grant select on table public.school_attendance to authenticated;
create policy schools_read on public.schools for select to authenticated using (schools_private.has_role(id));
create policy branches_read on public.school_branches for select to authenticated using (schools_private.has_role(school_id));
create policy memberships_read on public.school_memberships for select to authenticated using (user_id=(select auth.uid()) and active and schools_private.has_role(school_id));
create policy classes_read on public.school_classes for select to authenticated using (schools_private.has_role(school_id));
create policy students_read on public.school_students for select to authenticated using (schools_private.can_read_student(school_id,id));
create policy admissions_read on public.school_admissions for select to authenticated using
 (schools_private.has_role(school_id,array['owner','principal','vice_principal','administrator','receptionist']::public.school_role[]));
create policy attendance_read on public.school_attendance for select to authenticated using (schools_private.can_read_student(school_id,student_id));
alter table schools_private.guardians enable row level security;
revoke all on table schools_private.guardians from public,anon,authenticated;
alter table schools_private.teacher_classes enable row level security;
revoke all on table schools_private.teacher_classes from public,anon,authenticated;
alter table schools_private.platform_operators enable row level security;
revoke all on table schools_private.platform_operators from public,anon,authenticated;
commit;
