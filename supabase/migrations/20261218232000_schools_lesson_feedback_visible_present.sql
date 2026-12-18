create or replace function schools_private.eligible_lesson_feedback(t uuid, target uuid)
returns table(lesson_id uuid, student_id uuid, teacher_id uuid, subject_name text, class_name text, teacher_name text, ends_at timestamptz)
language sql stable security definer set search_path = ''
as $function$
 select l.id,s.id,l.teacher_user_id,sub.name::text,c.name::text,coalesce(d.display_name,'Teacher')::text,l.ends_at
 from public.school_students s
 join public.school_lessons l on l.school_id=s.school_id
 join public.school_subjects sub on sub.school_id=l.school_id and sub.id=l.subject_id
 join public.school_classes c on c.school_id=l.school_id and c.id=l.class_id
 left join schools_private.lesson_attendance_publications p on p.school_id=l.school_id and p.lesson_id=l.id
 left join schools_private.lesson_attendance m on m.school_id=l.school_id and m.lesson_id=l.id and m.student_id=s.id
 left join public.school_staff_directory d on d.school_id=l.school_id and d.user_id=l.teacher_user_id
 where s.school_id=t and s.user_id=(select auth.uid())
 and l.teacher_user_id is not null and l.teacher_user_id<>s.user_id
 and (target is null or l.id=target)
 and l.ends_at<=statement_timestamp() and l.ends_at>statement_timestamp()-interval '168 hours'
 -- Preserve frozen published rosters. Without one, only evidence for this exact
 -- pupil and lesson can qualify, not daily attendance or the class assignment.
 and case when p.published_at is not null then s.id=any(p.pupil_ids)
   else m.student_id is not null or exists(
    select 1 from schools_private.lesson_attendance_corrections a
    where a.school_id=l.school_id and a.lesson_id=l.id and a.student_id=s.id
   ) end
 and schools_private.visible_register_status(t,l.id,s.id,l.begins_at,m.status,m.teacher_draft,p.published_at)::text='present'
 and not exists(select from schools_private.lesson_feedback f where f.school_id=t and f.lesson_id=l.id and f.student_id=s.id)
 order by l.ends_at desc,l.id;
$function$;
