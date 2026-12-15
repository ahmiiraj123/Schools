begin;
create table public.school_staff_directory (
 school_id uuid not null, user_id uuid not null, staff_role public.school_role not null check (staff_role not in ('student','parent')),
 display_name text not null check(char_length(btrim(display_name)) between 1 and 120),
 department text check(char_length(department) <= 120),
 created_at timestamptz not null default statement_timestamp(),
 created_by uuid default auth.uid() references auth.users(id) on delete set null,
 primary key(school_id,user_id),
 foreign key(school_id,user_id,staff_role) references public.school_memberships(school_id,user_id,role) on delete cascade);
create table public.school_leave_requests (
 school_id uuid not null, id uuid not null default gen_random_uuid(), employee_id uuid not null default auth.uid(),
 starts_on date not null, ends_on date not null,
 category text not null check(category in ('annual','personal','other')),
 requested_at timestamptz not null default statement_timestamp(),
 primary key(school_id,id),
 foreign key(school_id,employee_id) references public.school_staff_directory(school_id,user_id),
 check(ends_on>=starts_on and (ends_on-starts_on)<=365));
create index school_leave_employee on public.school_leave_requests(school_id,employee_id,requested_at desc);
create table public.school_leave_decisions (
 school_id uuid not null, request_id uuid not null,
 decision text not null check(decision in ('approved','rejected')),
 decided_by uuid default auth.uid() references auth.users(id) on delete set null,
 decided_at timestamptz not null default statement_timestamp(),
 primary key(school_id,request_id),
 foreign key(school_id,request_id) references public.school_leave_requests(school_id,id));
alter table public.school_staff_directory enable row level security;
alter table public.school_leave_requests enable row level security;
alter table public.school_leave_decisions enable row level security;
revoke all on public.school_staff_directory,public.school_leave_requests,public.school_leave_decisions from public,anon,authenticated;
grant select on public.school_staff_directory,public.school_leave_requests,public.school_leave_decisions to authenticated;
grant insert(school_id,user_id,staff_role,display_name,department),update(display_name,department) on public.school_staff_directory to authenticated;
grant insert(school_id,starts_on,ends_on,category) on public.school_leave_requests to authenticated;
grant insert(school_id,request_id,decision) on public.school_leave_decisions to authenticated;
create policy directory_read on public.school_staff_directory for select to authenticated using (
 schools_private.has_role(school_id,array['owner','administrator','hr_manager']::public.school_role[]) or
 (user_id=(select auth.uid()) and schools_private.has_role(school_id,array[staff_role])));
create policy directory_insert on public.school_staff_directory for insert to authenticated with check (
 created_by=(select auth.uid()) and schools_private.has_role(school_id,array['owner','administrator','hr_manager']::public.school_role[]));
create policy directory_edit on public.school_staff_directory for update to authenticated using (
 schools_private.has_role(school_id,array['owner','administrator','hr_manager']::public.school_role[])) with check (
 schools_private.has_role(school_id,array['owner','administrator','hr_manager']::public.school_role[]));
create policy leave_read on public.school_leave_requests for select to authenticated using (
 schools_private.has_role(school_id,array['owner','administrator','hr_manager']::public.school_role[]) or (
 employee_id=(select auth.uid()) and exists(select 1 from public.school_staff_directory d
 where d.school_id=school_leave_requests.school_id and d.user_id=school_leave_requests.employee_id and
 schools_private.has_role(d.school_id,array[d.staff_role]))));
create policy leave_submit on public.school_leave_requests for insert to authenticated with check (
 employee_id=(select auth.uid()) and exists(select 1 from public.school_staff_directory d
 where d.school_id=school_leave_requests.school_id and d.user_id=school_leave_requests.employee_id and
 schools_private.has_role(d.school_id,array[d.staff_role])));
create policy decision_read on public.school_leave_decisions for select to authenticated using (
 exists(select 1 from public.school_leave_requests r where r.school_id=school_leave_decisions.school_id and r.id=school_leave_decisions.request_id));
create policy decision_append on public.school_leave_decisions for insert to authenticated with check (
 decided_by=(select auth.uid()) and schools_private.has_role(school_id,array['owner','administrator','hr_manager']::public.school_role[])
 and exists(select 1 from public.school_leave_requests r where r.school_id=school_leave_decisions.school_id
 and r.id=school_leave_decisions.request_id and r.employee_id<>(select auth.uid())));
create table schools_private.staff_directory_edit_audit (
 event_id uuid primary key default gen_random_uuid(), school_id uuid not null, employee_id uuid not null,
 acted_by uuid not null, acted_at timestamptz not null default statement_timestamp());
alter table schools_private.staff_directory_edit_audit enable row level security;
revoke all on schools_private.staff_directory_edit_audit from public,anon,authenticated;
create function schools_private.audit_staff_directory_edit() returns trigger language plpgsql security definer set search_path='' as $$
begin
 if auth.uid() is not null and
    (old.display_name is distinct from new.display_name or old.department is distinct from new.department) then
  insert into schools_private.staff_directory_edit_audit(school_id,employee_id,acted_by)
  values(new.school_id,new.user_id,auth.uid());
 end if;
 return new;
end $$;
revoke execute on function schools_private.audit_staff_directory_edit() from public,anon,authenticated;
create trigger staff_directory_edit_audit after update on public.school_staff_directory
for each row execute function schools_private.audit_staff_directory_edit();
commit;