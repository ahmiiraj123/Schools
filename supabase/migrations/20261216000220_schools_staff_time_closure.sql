begin;
create table schools_private.staff_time_closures(
 school_id uuid not null,entry_id uuid not null,actor_id uuid not null,
 reason text not null check(char_length(trim(reason)) between 5 and 300),
 clocked_out_at timestamptz not null, recorded_at timestamptz not null default now(),
 primary key(school_id,entry_id),
 foreign key(school_id,entry_id) references public.school_staff_time_entries(school_id,id));
alter table schools_private.staff_time_closures enable row level security;
revoke all on schools_private.staff_time_closures from public,anon,authenticated;
create function public.schools_hr_close_staff_time(p_school_id uuid,p_entry_id uuid,p_clocked_out_at timestamptz,p_reason text)
returns uuid language plpgsql security definer set search_path='' as $$
declare v_entry public.school_staff_time_entries; v_closure schools_private.staff_time_closures; v_reason text:=trim(p_reason);
begin
 if not schools_private.has_role(p_school_id,array['owner','administrator','hr_manager']::public.school_role[])
 then raise exception 'Staff time adjustment access denied' using errcode='42501'; end if;
 if p_clocked_out_at is null or not isfinite(p_clocked_out_at) or p_clocked_out_at>clock_timestamp() or v_reason is null or char_length(v_reason) not between 5 and 300
 then raise exception 'Provide a verified past time and reason' using errcode='22023'; end if;
 select * into v_entry from public.school_staff_time_entries where school_id=p_school_id and id=p_entry_id;
 if not found then raise exception 'Staff shift not found' using errcode='22023'; end if;
 if v_entry.employee_id=auth.uid() then raise exception 'A different manager must correct your shift' using errcode='42501'; end if;
 perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(p_school_id::text||':staff-time:'||v_entry.employee_id::text,0));
 select * into v_closure from schools_private.staff_time_closures where school_id=p_school_id and entry_id=p_entry_id;
 if found then
  if (v_closure.clocked_out_at,v_closure.reason,v_closure.actor_id) is distinct from (p_clocked_out_at,v_reason,auth.uid())
  then raise exception 'Shift has already been corrected' using errcode='22023'; end if;
  return p_entry_id;
 end if;
 update public.school_staff_time_entries set clocked_out_at=p_clocked_out_at,clock_out_request_id=gen_random_uuid()
 where school_id=p_school_id and id=p_entry_id and clocked_out_at is null and p_clocked_out_at>=clocked_in_at;
 if not found then raise exception 'Shift is closed or the time predates clock-in' using errcode='22023'; end if;
 insert into schools_private.staff_time_closures(school_id,entry_id,actor_id,reason,clocked_out_at)
 values(p_school_id,p_entry_id,auth.uid(),v_reason,p_clocked_out_at);
 perform schools_private.log_write(p_school_id,'staff_time.manager_closed',p_entry_id);
 return p_entry_id;
end $$;
revoke all on function public.schools_hr_close_staff_time(uuid,uuid,timestamptz,text) from public,anon,authenticated;
grant execute on function public.schools_hr_close_staff_time(uuid,uuid,timestamptz,text) to authenticated;
commit;
