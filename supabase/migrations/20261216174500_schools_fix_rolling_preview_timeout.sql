CREATE OR REPLACE FUNCTION schools_private.repeat_timetable_month(p_school uuid, p_branch uuid, p_month date, p_pattern jsonb)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
 with context as materialized (
  select schools_private.planning_zone(p_school) as zone,p.config
  from public.school_timetable_plans p where p.school_id=p_school and p.branch_id=p_branch
 ), proposed as materialized (
  select d.day,p.*,((d.day+p.starts) at time zone c.zone) as begins_at,((d.day+p.ends) at time zone c.zone) as ends_at,c.zone,c.config
  from context c cross join lateral (
   select p_month+i as day from generate_series(0,((p_month+interval '1 month')::date-p_month)-1) i
  ) d join jsonb_to_recordset(p_pattern) p(class_id uuid,subject_id uuid,teacher_user_id uuid,room text,weekday int,starts time,ends time)
   on p.weekday=extract(isodow from d.day)::int
 ), evaluated as materialized (
  select q.*,coalesce(c.name,'Class removed') as class_name,coalesce(s.name,'Subject removed') as subject_name,
   coalesce(sd.display_name,'Teacher') as teacher_name,
   case
    when exists(select from public.school_lessons l where l.school_id=p_school and l.class_id=q.class_id and l.subject_id=q.subject_id and l.teacher_user_id=q.teacher_user_id and l.room=q.room and l.begins_at=q.begins_at and l.ends_at=q.ends_at) then 'already'
    when c.id is null or not exists(select from public.school_class_subjects cs where cs.school_id=p_school and cs.class_id=q.class_id and cs.subject_id=q.subject_id) then 'Class or subject no longer available'
    when not exists(select from public.school_memberships m where m.school_id=p_school and m.role='teacher' and m.active and m.user_id=q.teacher_user_id)
      or not exists(select from jsonb_to_recordset(q.config->'qualifications') z(class_id uuid,subject_id uuid,teacher_user_id uuid)
       where (z.class_id,z.subject_id,z.teacher_user_id)=(q.class_id,q.subject_id,q.teacher_user_id))
      then 'Teacher is no longer eligible'
    when not exists(select from public.school_timetable_rooms r where r.school_id=p_school and r.branch_id=p_branch and r.room_key=q.room and r.available) then 'Room unavailable'
    when not exists(select from jsonb_array_elements_text(q.config->'days') w(d) where w.d::int=q.weekday)
      or q.starts<(q.config->>'start')::time or q.ends>(q.config->>'end')::time
      or q.ends_at<=q.begins_at or q.ends_at-q.begins_at>interval '12 hours'
      or schools_private.period_hits_break(q.config,q.begins_at,q.ends_at,q.zone)
      then 'Outside current hours or overlaps a break'
    when exists(select from public.school_lessons l where l.school_id=p_school
       and (l.class_id=q.class_id or l.teacher_user_id=q.teacher_user_id or (l.branch_id=p_branch and l.room=q.room))
       and l.begins_at<q.ends_at and q.begins_at<l.ends_at) then 'Class, teacher or room conflict'
    else 'ready'
   end result
  from proposed q
  left join public.school_classes c on c.school_id=p_school and c.branch_id=p_branch and c.id=q.class_id
  left join public.school_subjects s on s.school_id=p_school and s.id=q.subject_id
  left join public.school_staff_directory sd on sd.school_id=p_school and sd.user_id=q.teacher_user_id
  where q.begins_at>=statement_timestamp()
 ), summaries as (
  select class_name,subject_name,result as reason,count(*) as count
  from evaluated where result not in ('ready','already') group by 1,2,3
 )
 select jsonb_build_object(
  'slots',coalesce((select jsonb_agg(jsonb_build_object('class_id',class_id,'subject_id',subject_id,'teacher_user_id',teacher_user_id,
    'class_name',class_name,'subject_name',subject_name,'teacher_name',teacher_name,'room',room,'begins_at',begins_at,'ends_at',ends_at)
    order by begins_at,class_id,subject_id) from evaluated where result='ready'),'[]'),
  'missing',coalesce((select jsonb_agg(to_jsonb(s) order by class_name,subject_name,reason) from summaries s),'[]'),
  'already',(select count(*) from evaluated where result='already')
 )
$function$;
