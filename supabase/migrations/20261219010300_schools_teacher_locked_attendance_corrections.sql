begin;

-- Teacher corrections are deliberately separate from the Owner/Admin correction RPC:
-- this path never edits the original mark, approved leave, or an imported mark.
create function public.schools_teacher_locked_attendance_can_correct(p_school_id uuid,p_lesson_id uuid)
returns boolean language sql stable security definer set search_path='' as $$
 select exists(select from public.school_lessons l
  where l.school_id=p_school_id and l.id=p_lesson_id
    and l.teacher_user_id=(select auth.uid())
    and l.begins_at<=statement_timestamp()
    and coalesce(schools_private.teacher_action_allowed(p_school_id,'attendance_correct_locked'),false)
    and coalesce(schools_private.owns_exact_lesson(l.school_id,l.id,l.class_id,l.teacher_user_id,l.subject_id),false)
    and (exists(select from schools_private.lesson_attendance_publications p
           where p.school_id=l.school_id and p.lesson_id=l.id)
         or schools_private.lesson_attendance_deadline(l.school_id,l.ends_at)<=statement_timestamp()))
$$;
revoke all on function public.schools_teacher_locked_attendance_can_correct(uuid,uuid) from public,anon,authenticated,service_role;
grant execute on function public.schools_teacher_locked_attendance_can_correct(uuid,uuid) to authenticated;

create function public.schools_teacher_correct_locked_lesson_attendance(
 p_school_id uuid,p_lesson_id uuid,p_student_id uuid,p_status text,p_reason text)
returns jsonb language plpgsql security definer set search_path='' as $$
declare
 l public.school_lessons%rowtype;
 published schools_private.lesson_attendance_publications%rowtype;
 evidence schools_private.lesson_attendance%rowtype;
 uid uuid:=auth.uid();
 prior text;
 correction_id uuid;
begin
 -- Serialize the authorized write with grant revocation before register lock acquisition.
 if uid is null or not coalesce(schools_private.lock_teacher_action_allowed(p_school_id,'attendance_correct_locked'),false) then
  raise exception 'Teacher permission to correct locked attendance is required.' using errcode='42501';end if;
 if p_status is null or p_status not in ('present','absent','late','excused') or p_reason is null
   or length(btrim(p_reason)) not between 1 and 500 or p_reason !~ '[^[:space:]]' then
  raise exception 'A valid attendance mark and a correction reason are required.' using errcode='22023';end if;
 perform schools_private.lock_attendance_register(p_school_id,p_lesson_id);
 select * into l from public.school_lessons where school_id=p_school_id and id=p_lesson_id for share;
 if not found or l.teacher_user_id is distinct from uid
    or not coalesce(schools_private.owns_exact_lesson(l.school_id,l.id,l.class_id,l.teacher_user_id,l.subject_id),false) then
  raise exception 'Lesson attendance not authorized.' using errcode='42501';end if;
 -- Lock the effective assignment. Temporary covers apply only to this exact lesson.
 perform 1 from public.school_teacher_subjects t where t.school_id=l.school_id and t.class_id=l.class_id
   and t.subject_id=l.subject_id and t.teacher_user_id=uid for share;
 if not found then
  perform 1 from schools_private.period_teacher_overrides t where t.school_id=l.school_id and t.lesson_id=l.id
   and t.class_id=l.class_id and t.subject_id=l.subject_id and t.teacher_user_id=uid for share;
  if not found then raise exception 'Lesson attendance not authorized.' using errcode='42501';end if;
 end if;
 perform 1 from public.school_students s where s.school_id=l.school_id and s.class_id=l.class_id and s.id=p_student_id for share;
 if not found then raise exception 'Student is not in the lesson class.' using errcode='42501';end if;
 perform schools_private.student_leave_lock(p_school_id,p_student_id);
 select * into published from schools_private.lesson_attendance_publications p
   where p.school_id=p_school_id and p.lesson_id=p_lesson_id;
 -- Deadline settings can only change the draft case, never reopen a published register.
 if l.begins_at>clock_timestamp() or (published.published_at is null and
       clock_timestamp()<schools_private.lesson_attendance_deadline(l.school_id,l.ends_at)) then
  raise exception 'This attendance is not locked. Use the ordinary marking tools.' using errcode='P0020';end if;
 if published.published_at is not null and not (p_student_id=any(published.pupil_ids)) then
  raise exception 'Student is not on this published register.' using errcode='42501';end if;
 if schools_private.student_leave_covers(p_school_id,p_student_id,l.begins_at)
    or schools_private.register_leave_covers(p_school_id,p_student_id,l.begins_at,published.published_at) then
  raise exception 'Approved leave cannot be corrected by a teacher.' using errcode='P0018';end if;
 select * into evidence from schools_private.lesson_attendance a
  where a.school_id=p_school_id and a.lesson_id=p_lesson_id and a.student_id=p_student_id for share;
 if not found or evidence.teacher_draft is not true or evidence.status is null then
  raise exception 'Teachers can correct existing lesson marks, not blank or imported marks.' using errcode='P0020';end if;
 -- The grant and assignment must still be effective at the write, not just when opened.
 if not coalesce(schools_private.teacher_action_allowed(p_school_id,'attendance_correct_locked'),false)
    or not coalesce(schools_private.owns_exact_lesson(l.school_id,l.id,l.class_id,l.teacher_user_id,l.subject_id),false) then
  raise exception 'Teacher permission to correct locked attendance is required.' using errcode='42501';end if;
 -- Use the exact underlying draft as previous evidence after its deadline, with
 -- any previous audited override taking precedence, as for a published register.
 select schools_private.visible_register_status(p_school_id,p_lesson_id,p_student_id,l.begins_at,
  evidence.status,false,published.published_at) into prior;
 if prior is not distinct from p_status then
  raise exception 'Choose a mark different from the current status.' using errcode='22023';end if;
 insert into schools_private.lesson_attendance_corrections(school_id,lesson_id,student_id,status,previous_status,reason,actor_id)
 values(p_school_id,p_lesson_id,p_student_id,p_status,prior,btrim(p_reason),uid) returning id into correction_id;
 perform schools_private.log_write(p_school_id,'lesson.attendance_corrected',correction_id);
 return jsonb_build_object('corrected',true);
end $$;
revoke all on function public.schools_teacher_correct_locked_lesson_attendance(uuid,uuid,uuid,text,text) from public,anon,authenticated,service_role;
grant execute on function public.schools_teacher_correct_locked_lesson_attendance(uuid,uuid,uuid,text,text) to authenticated;

notify pgrst,'reload schema';
commit;
