begin;
-- Depends on the verified Guardian-to-child helper from Guardian attendance.
-- Only persisted lessons in the child's current class and active public rolling
-- timetable are eligible; former-class schedules and unpublished drafts aren't read.
create function public.schools_guardian_timetable_day(p_school_id uuid,p_student_id uuid,p_day date default null)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare
 child_class uuid; branch uuid; class_label text; zone text;
 instant timestamptz:=statement_timestamp();
 local_today date; target date; first_allowed date; last_allowed date;
 day_begin timestamptz; day_end timestamptz;
 active_rolling boolean; class_changed boolean; lesson_rows jsonb:='[]'::jsonb;
begin
 select c.class_id,k.branch_id,k.name into child_class,branch,class_label
 from schools_private.guardian_attendance_children(p_school_id) c
 join public.school_classes k on k.school_id=p_school_id and k.id=c.class_id
 where c.child_id=p_student_id;
 if not found then raise exception 'Linked child timetable is not available' using errcode='42501'; end if;

 zone:=schools_private.planning_zone(p_school_id);
 local_today:=(instant at time zone zone)::date;
 first_allowed:=local_today-30;last_allowed:=local_today+30;
 target:=coalesce(p_day,local_today);
 if not isfinite(target) or target not between first_allowed and last_allowed then
  raise exception 'Choose a date within 30 days of today' using errcode='22023';
 end if;
 day_begin:=target::timestamp at time zone zone;
 day_end:=(target+1)::timestamp at time zone zone;
 select exists(select from public.school_rolling_timetables r
  where r.school_id=p_school_id and r.branch_id=branch and r.active) into active_rolling;
 if active_rolling then
  select exists(select from schools_private.student_class_history h
   where h.school_id=p_school_id and h.student_id=p_student_id and h.class_id<>child_class) into class_changed;
  select coalesce(jsonb_agg(jsonb_build_object('subject_name',s.name,'class_name',class_label,
   'room',l.room,'begins_at',l.begins_at,'ends_at',l.ends_at) order by l.begins_at,l.ends_at,l.id),'[]'::jsonb)
  into lesson_rows
  from public.school_lessons l
  join public.school_subjects s on s.school_id=l.school_id and s.id=l.subject_id
  left join schools_private.lesson_attendance_publications pub on pub.school_id=l.school_id and pub.lesson_id=l.id
  left join schools_private.lesson_attendance m
   on m.school_id=l.school_id and m.lesson_id=l.id and m.student_id=p_student_id
  where l.school_id=p_school_id and l.class_id=child_class and l.branch_id=branch
   -- Lessons are capped at 12 h; bound both sides of the existing begins_at index.
   and l.begins_at>=day_begin-interval '12 hours' and l.begins_at<day_end and l.ends_at>day_begin
   and (
    -- For earlier dates (and already-ended periods when class history has
    -- changed), only positively evidenced enrollment can expose the lesson.
    (target>=local_today and (not class_changed or l.ends_at>instant))
    or case when pub.published_at is not null then p_student_id=any(pub.pupil_ids)
       else (m.student_id is not null or exists(select from schools_private.lesson_attendance_corrections x
         where x.school_id=l.school_id and x.lesson_id=l.id and x.student_id=p_student_id))
        and schools_private.visible_register_status(p_school_id,l.id,p_student_id,l.begins_at,m.status,m.teacher_draft,pub.published_at)
          in ('present','absent','late','excused')
      end
   );
 end if;
 return jsonb_build_object('date',target,'today',local_today,'min_date',first_allowed,'max_date',last_allowed,
  'time_zone',zone,'server_now',instant,'rolling_active',active_rolling,'periods',lesson_rows);
end $$;
revoke all on function public.schools_guardian_timetable_day(uuid,uuid,date) from public,anon,authenticated,service_role;
grant execute on function public.schools_guardian_timetable_day(uuid,uuid,date) to authenticated;
notify pgrst,'reload schema';
commit;
