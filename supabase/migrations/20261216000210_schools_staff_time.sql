begin;
create table public.school_staff_time_entries(
 school_id uuid not null references public.schools(id), id uuid not null default gen_random_uuid(),
 employee_id uuid not null, employee_name text not null check(char_length(trim(employee_name)) between 1 and 120),
 clocked_in_at timestamptz not null, clocked_out_at timestamptz,
 clock_in_request_id uuid not null, clock_out_request_id uuid,
 primary key(school_id,id),unique(school_id,employee_id,clock_in_request_id),unique(school_id,employee_id,clock_out_request_id),
 check((clocked_out_at is null)=(clock_out_request_id is null)),
 check(clocked_out_at is null or clocked_out_at>=clocked_in_at));
create unique index school_staff_time_one_open on public.school_staff_time_entries(school_id,employee_id) where clocked_out_at is null;
create index school_staff_time_history on public.school_staff_time_entries(school_id,clocked_in_at desc,id);
alter table public.school_staff_time_entries enable row level security;
revoke all on public.school_staff_time_entries from public,anon,authenticated;
grant select on public.school_staff_time_entries to authenticated;
create policy school_staff_time_read on public.school_staff_time_entries for select to authenticated using (
 schools_private.has_role(school_id,array['owner','administrator','hr_manager']::public.school_role[])
 or (employee_id=(select auth.uid()) and exists(select 1 from public.school_staff_directory d
   where d.school_id=school_staff_time_entries.school_id and d.user_id=school_staff_time_entries.employee_id
   and schools_private.has_role(d.school_id,array[d.staff_role]))));
create function schools_private.staff_time_identity(t uuid) returns text language sql stable set search_path='' as $$
 select d.display_name from public.school_staff_directory d join public.school_memberships m
 on m.school_id=d.school_id and m.user_id=d.user_id and m.role=d.staff_role
 where d.school_id=t and d.user_id=(select auth.uid()) and d.staff_role not in ('student','parent') and m.active
 and schools_private.has_role(t,array[d.staff_role]);
$$;
revoke all on function schools_private.staff_time_identity(uuid) from public,anon,authenticated;
create function public.schools_staff_clock_in(p_school_id uuid,p_request_id uuid) returns uuid
language plpgsql security definer set search_path='' as $$
declare v_user uuid:=auth.uid();v_name text;v_id uuid;
begin
 if p_request_id is null then raise exception 'Missing request key' using errcode='22023'; end if;
 v_name:=schools_private.staff_time_identity(p_school_id);
 if v_name is null then raise exception 'Active staff registration required' using errcode='42501'; end if;
 perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(p_school_id::text||':staff-time:'||v_user::text,0));
 select id into v_id from public.school_staff_time_entries where school_id=p_school_id and employee_id=v_user and clock_in_request_id=p_request_id;
 if found then return v_id; end if;
 if exists(select 1 from public.school_staff_time_entries where school_id=p_school_id and employee_id=v_user and clocked_out_at is null)
 then raise exception 'Clock out of the active shift first' using errcode='22023'; end if;
 insert into public.school_staff_time_entries(school_id,employee_id,employee_name,clocked_in_at,clock_in_request_id)
 values(p_school_id,v_user,v_name,clock_timestamp(),p_request_id) returning id into v_id;
 perform schools_private.log_write(p_school_id,'staff_time.clocked_in',v_id);
 return v_id;
end $$;
create function public.schools_staff_clock_out(p_school_id uuid,p_entry_id uuid,p_request_id uuid) returns uuid
language plpgsql security definer set search_path='' as $$
declare v_user uuid:=auth.uid();v_id uuid;
begin
 if p_request_id is null or p_entry_id is null then raise exception 'Missing entry or request key' using errcode='22023'; end if;
 if schools_private.staff_time_identity(p_school_id) is null then raise exception 'Active staff registration required' using errcode='42501'; end if;
 perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(p_school_id::text||':staff-time:'||v_user::text,0));
 select id into v_id from public.school_staff_time_entries where school_id=p_school_id and employee_id=v_user and clock_out_request_id=p_request_id;
 if found then
  if v_id<>p_entry_id then raise exception 'Request already used for another shift' using errcode='22023'; end if;
  return v_id;
 end if;
 update public.school_staff_time_entries set clocked_out_at=greatest(clock_timestamp(),clocked_in_at),clock_out_request_id=p_request_id
 where school_id=p_school_id and employee_id=v_user and id=p_entry_id and clocked_out_at is null returning id into v_id;
 if not found then raise exception 'Current shift not found' using errcode='22023'; end if;
 perform schools_private.log_write(p_school_id,'staff_time.clocked_out',v_id);
 return v_id;
end $$;
revoke all on function public.schools_staff_clock_in(uuid,uuid),public.schools_staff_clock_out(uuid,uuid,uuid) from public,anon,authenticated;
grant execute on function public.schools_staff_clock_in(uuid,uuid),public.schools_staff_clock_out(uuid,uuid,uuid) to authenticated;
commit;
