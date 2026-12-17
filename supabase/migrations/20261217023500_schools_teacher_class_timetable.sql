begin;
-- Read-only timetable for the active teacher's current linked classes.
create function public.schools_teacher_class_timetable(p_school_id uuid,p_branch_id uuid default null,p_class_id uuid default null)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare actor uuid:=auth.uid(); zone text; start_day date; end_day date; classes jsonb; slots jsonb;
begin
 if actor is null or not coalesce(schools_private.has_role(p_school_id,array['teacher']::public.school_role[]),false)
  or exists(select from schools_private.teacher_panel_preferences p where p.school_id=p_school_id
    and p.teacher_user_id=actor and not ('timetable'=any(p.panels))) then
  raise exception 'Teacher timetable access required' using errcode='42501';
 end if;
 if p_branch_id is not null and not exists(select from public.school_branches b where b.school_id=p_school_id and b.id=p_branch_id) then
  raise exception 'Timetable branch not available' using errcode='22023';
 end if;
 zone:=schools_private.planning_zone(p_school_id);
 start_day:=(statement_timestamp() at time zone zone)::date; end_day:=start_day+35;
 if p_class_id is null then
  select coalesce(jsonb_agg(to_jsonb(c) order by lower(c.name),c.branch_name,c.id),'[]'::jsonb) into classes
  from (select cl.id,cl.name,b.name branch_name from public.school_classes cl
   join public.school_branches b on b.school_id=cl.school_id and b.id=cl.branch_id
   where cl.school_id=p_school_id and (p_branch_id is null or cl.branch_id=p_branch_id)
    and exists(select from schools_private.current_teacher_classes tc where tc.school_id=cl.school_id
     and tc.class_id=cl.id and tc.teacher_user_id=actor)
  ) c;
  return jsonb_build_object('time_zone',zone,'classes',classes);
 end if;
 if not exists(select from public.school_classes c join schools_private.current_teacher_classes t
  on t.school_id=c.school_id and t.class_id=c.id
  where c.school_id=p_school_id and c.id=p_class_id and t.teacher_user_id=actor and (p_branch_id is null or c.branch_id=p_branch_id)) then
  raise exception 'Linked class not available' using errcode='42501';
 end if;
 select coalesce(jsonb_agg(to_jsonb(p)-'id' order by p.begins_at,p.id),'[]'::jsonb) into slots
 from (select l.id,l.class_id,c.name class_name,b.name branch_name,s.name subject_name,l.room,l.begins_at,l.ends_at
  from public.school_lessons l join public.school_classes c on c.school_id=l.school_id and c.id=l.class_id and c.branch_id=l.branch_id
  join public.school_branches b on b.school_id=l.school_id and b.id=l.branch_id
  join public.school_subjects s on s.school_id=l.school_id and s.id=l.subject_id
  where l.school_id=p_school_id and l.class_id=p_class_id and l.teacher_user_id=actor
   and l.ends_at>(start_day::timestamp at time zone zone) and l.begins_at<(end_day::timestamp at time zone zone)
   and (schools_private.attendance_owns_subject_lesson(p_school_id,l.class_id,l.teacher_user_id,l.subject_id)
     or schools_private.period_cover_for_actor(p_school_id,l.id,l.class_id,l.teacher_user_id,l.subject_id))
  order by l.begins_at,l.id limit 501
 ) p;
 return jsonb_build_object('time_zone',zone,'slots',slots,'truncated',jsonb_array_length(slots)>500);
end $$;
revoke all on function public.schools_teacher_class_timetable(uuid,uuid,uuid) from public,anon,authenticated;
grant execute on function public.schools_teacher_class_timetable(uuid,uuid,uuid) to authenticated;
notify pgrst,'reload schema';
commit;
