begin;
create function schools_private.remove_timetable_periods(p_school_id uuid,p_branch_id uuid,p_from date,p_days integer,p_fingerprint text default null)
returns jsonb language plpgsql security definer set search_path to '' as $$
declare zone text; from_time timestamptz; through_time timestamptz; cutoff timestamptz; ids uuid[]; stamp text; protected int; total int; removed int; bname text; rolling boolean;
begin
 if not coalesce(schools_private.has_role(p_school_id,array['owner','administrator']::public.school_role[]),false) then
  raise exception 'Only school owners and administrators can delete timetable periods' using errcode='42501';
 end if;
 select b.name into bname from public.school_branches b where b.school_id=p_school_id and b.id=p_branch_id;
 if not found then raise exception 'Select a branch in this school' using errcode='42501';end if;
 zone:=schools_private.planning_zone(p_school_id);
 if p_from is null or not isfinite(p_from) or p_days is null or p_days not between 1 and 31
   or abs(p_from-(now() at time zone zone)::date)>730 then raise exception 'Select a valid timetable date range' using errcode='22023';end if;
 if p_fingerprint is not null then
  if p_fingerprint!~'^[0-9a-f]{32}$' then raise exception 'Preview the deletion again' using errcode='22023';end if;
  perform pg_advisory_xact_lock(hashtextextended(p_school_id::text,8141));
  perform 1 from public.school_lessons l where l.school_id=p_school_id and l.branch_id=p_branch_id
   and l.begins_at>=(p_from::timestamp at time zone zone) and l.begins_at<((p_from+p_days)::timestamp at time zone zone) for update;
 end if;
 cutoff:=clock_timestamp();
 from_time:=p_from::timestamp at time zone zone;through_time:=(p_from+p_days)::timestamp at time zone zone;
 select count(*) into total from public.school_lessons l where l.school_id=p_school_id and l.branch_id=p_branch_id and l.begins_at>=from_time and l.begins_at<through_time;
 select coalesce(array_agg(l.id order by l.id),'{}'),md5(coalesce(string_agg(concat_ws('|',l.id,l.begins_at,l.ends_at,l.room,l.teacher_user_id,l.class_id,l.subject_id),',' order by l.id),''))
 into ids,stamp
 from public.school_lessons l where l.school_id=p_school_id and l.branch_id=p_branch_id and l.begins_at>=from_time and l.begins_at<through_time
  and l.begins_at>cutoff
  and not exists(select 1 from schools_private.lesson_attendance la where la.school_id=l.school_id and la.lesson_id=l.id);
 protected:=total-cardinality(ids);
 rolling:=exists(select 1 from public.school_rolling_timetables r where r.school_id=p_school_id and r.branch_id=p_branch_id and r.active);
 if p_fingerprint is null then
  return jsonb_build_object('branch',bname,'from',p_from,'through',p_from+p_days-1,'eligible',cardinality(ids),'kept',protected,'rolling',rolling,'fingerprint',stamp);
 end if;
 if stamp is distinct from p_fingerprint then raise exception 'The timetable changed. Review the deletion again.' using errcode='40001';end if;
 delete from public.school_lessons l where l.school_id=p_school_id and l.branch_id=p_branch_id and l.id=any(ids)
  and l.begins_at>cutoff and not exists(select 1 from schools_private.lesson_attendance la where la.school_id=l.school_id and la.lesson_id=l.id);
 get diagnostics removed=row_count;
 if removed<>cardinality(ids) then raise exception 'The timetable changed. Review the deletion again.' using errcode='40001';end if;
 if removed>0 then
  insert into schools_private.audit_log(school_id,actor_id,action,target_id)
  values(p_school_id,auth.uid(),'timetable.future_periods_deleted',p_branch_id);
 end if;
 return jsonb_build_object('removed',removed,'kept',protected,'rolling',rolling);
end $$;
revoke all on function schools_private.remove_timetable_periods(uuid,uuid,date,integer,text) from public,anon;
grant execute on function schools_private.remove_timetable_periods(uuid,uuid,date,integer,text) to authenticated;
create function public.schools_remove_timetable_periods(p_school_id uuid,p_branch_id uuid,p_from date,p_days integer,p_fingerprint text default null)
returns jsonb language sql security invoker set search_path to '' as $$
 select schools_private.remove_timetable_periods(p_school_id,p_branch_id,p_from,p_days,p_fingerprint)
$$;
revoke all on function public.schools_remove_timetable_periods(uuid,uuid,date,integer,text) from public,anon;
grant execute on function public.schools_remove_timetable_periods(uuid,uuid,date,integer,text) to authenticated;
commit;
