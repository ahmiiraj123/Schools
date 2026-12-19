begin;
-- Keep parent performance deliberately separate from staff/student selectors.
-- The exact active guardian-child link is resolved again for every call.
create function public.schools_guardian_assessment_performance(
 p_school_id uuid,p_student_id uuid,p_limit int default 100,p_offset int default 0
) returns jsonb language plpgsql stable security definer set search_path='' as $$
declare feed jsonb;
begin
 if p_student_id is null or not exists(select from schools_private.guardian_attendance_children(p_school_id) c
  where c.child_id=p_student_id) then
  raise exception 'Linked child performance is not available' using errcode='42501';
 end if;
 if p_limit is null or p_limit not between 1 and 100 or p_offset is null or p_offset not between 0 and 10000 then
  raise exception 'Choose a valid performance page' using errcode='22023';
 end if;
 -- Existing school settings, publishing rules and historical class context stay authoritative.
 feed:=schools_private.assessment_performance(p_school_id,null,p_student_id,p_limit,p_offset);
 return (
  select coalesce(jsonb_agg(jsonb_build_object(
   'student_id',p_student_id,'source',r->'source','title',r->'title','assessment_date',r->'assessment_date',
   'class_name',r->'class_name','subject_name',r->'subject_name','status',r->'status',
   'marks',r->'marks','max_marks',r->'max_marks'
  ) order by n),'[]'::jsonb)
  from jsonb_array_elements(feed) with ordinality as item(r,n)
  where r->>'student_id'=p_student_id::text
 );
end $$;

create function public.schools_guardian_performance_attendance(
 p_school_id uuid,p_student_id uuid,p_period text default 'month',p_anchor date default null
) returns jsonb language plpgsql stable security definer set search_path='' as $$
declare linked_class uuid; stats jsonb;
begin
 select c.class_id into linked_class
 from schools_private.guardian_attendance_children(p_school_id) c
 where c.child_id=p_student_id;
 if not found then raise exception 'Linked child performance is not available' using errcode='42501';end if;
 if p_period is null or p_period not in ('week','month','year') or
  (p_anchor is not null and (not isfinite(p_anchor) or p_anchor not between date '0002-01-01' and
   (statement_timestamp() at time zone schools_private.planning_zone(p_school_id))::date)) then
  raise exception 'Choose a valid attendance date and period' using errcode='22023';
 end if;
 stats:=schools_private.attendance_summary_for_pupil(p_school_id,p_student_id,linked_class,p_period,p_anchor);
 -- Only the day-count and trend components; no day-by-day evidence in this panel.
 return jsonb_build_object(
  'period',stats->'period','start_date',stats->'start_date','end_date',stats->'end_date',
  'today',stats->'today','present',stats->'present','late',stats->'late','absent',stats->'absent',
  'attendance_percent',stats->'attendance_percent','trend',stats->'trend'
 );
end $$;

revoke all on function public.schools_guardian_assessment_performance(uuid,uuid,int,int),
 public.schools_guardian_performance_attendance(uuid,uuid,text,date) from public,anon,authenticated,service_role;
grant execute on function public.schools_guardian_assessment_performance(uuid,uuid,int,int),
 public.schools_guardian_performance_attendance(uuid,uuid,text,date) to authenticated;
notify pgrst,'reload schema';
commit;
