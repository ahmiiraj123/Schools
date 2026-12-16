begin;

-- A day view may contain completed lessons. The existing upcoming/monthly
-- timetable APIs retain their prior time windows and response shapes.
create function schools_private.timetable_today(p_school_id uuid,p_branch_id uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare actor uuid:=auth.uid(); teacher boolean; pupil boolean;
 zone text; instant timestamptz:=statement_timestamp(); local_today date; day_begin timestamptz; day_end timestamptz;
 active_branches uuid[]; result jsonb;
begin
 teacher:=coalesce(schools_private.has_role(p_school_id,array['teacher']::public.school_role[]),false);
 pupil:=coalesce(schools_private.has_role(p_school_id,array['student']::public.school_role[]),false);
 if actor is null or not (teacher or pupil)
  or (teacher and exists(select from schools_private.teacher_panel_preferences p
    where p.school_id=p_school_id and p.teacher_user_id=actor and not ('timetable'=any(p.panels)))) then
  raise exception 'Today timetable access required' using errcode='42501';
 end if;
 if p_branch_id is not null and not exists(select from public.school_branches b
   where b.school_id=p_school_id and b.id=p_branch_id) then
  raise exception 'Timetable branch not available' using errcode='22023';
 end if;
 zone:=schools_private.planning_zone(p_school_id);
 local_today:=(instant at time zone zone)::date;
 day_begin:=local_today::timestamp at time zone zone;
 day_end:=(local_today+1)::timestamp at time zone zone;
 active_branches:=schools_private.visible_rolling_branches(p_school_id,p_branch_id);

 with scoped_classes as materialized (
  select c.id,c.branch_id,c.name class_name
  from public.school_classes c
  where c.school_id=p_school_id and c.branch_id=any(active_branches)
   and (case when teacher then exists(
      select from schools_private.current_teacher_classes tc
      where tc.school_id=c.school_id and tc.class_id=c.id and tc.teacher_user_id=actor
     ) else exists(
      select from public.school_students s
      where s.school_id=c.school_id and s.class_id=c.id and s.user_id=actor
     ) end)
 ), periods as (
  select c.class_name,s.name subject_name,l.room,l.begins_at,l.ends_at,b.name branch_name,l.id
  from scoped_classes c
  join public.school_lessons l on l.school_id=p_school_id and l.class_id=c.id and l.branch_id=c.branch_id
  join public.school_subjects s on s.school_id=l.school_id and s.id=l.subject_id
  join public.school_branches b on b.school_id=l.school_id and b.id=c.branch_id
  where l.begins_at<day_end and l.ends_at>day_begin
   and (not teacher or schools_private.attendance_owns_subject_lesson(l.school_id,l.class_id,l.teacher_user_id,l.subject_id))
 )
 select jsonb_build_object(
  'today',local_today,'time_zone',zone,'server_now',instant,
  'rolling_active',exists(select from scoped_classes),
  'periods',coalesce((select jsonb_agg(to_jsonb(p)-'id' order by p.begins_at,p.ends_at,p.id) from periods p),'[]'::jsonb)
 ) into result;
 return result;
end $$;

create function public.schools_timetable_today(p_school_id uuid,p_branch_id uuid default null)
returns jsonb language sql stable security invoker set search_path='' as $$
 select schools_private.timetable_today(p_school_id,p_branch_id)
$$;
revoke all on function schools_private.timetable_today(uuid,uuid),public.schools_timetable_today(uuid,uuid) from public,anon,authenticated;
grant execute on function schools_private.timetable_today(uuid,uuid),public.schools_timetable_today(uuid,uuid) to authenticated;

commit;
