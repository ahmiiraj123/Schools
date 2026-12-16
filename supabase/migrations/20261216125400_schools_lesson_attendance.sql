-- Period attendance is separate from whole-day attendance and its reports.
create table schools_private.lesson_attendance (
 id uuid not null unique default gen_random_uuid(),
 school_id uuid not null,
 lesson_id uuid not null,
 student_id uuid not null,
 status text not null check(status in ('present','absent','late','excused')),
 marked_by uuid not null,
 updated_at timestamptz not null default now(),
 primary key(school_id,lesson_id,student_id),
 foreign key(school_id,lesson_id) references public.school_lessons(school_id,id),
 foreign key(school_id,student_id) references public.school_students(school_id,id)
);
alter table schools_private.lesson_attendance enable row level security;
revoke all on table schools_private.lesson_attendance from public,anon,authenticated;
create index school_lessons_attendance_day on public.school_lessons(school_id,begins_at,id);
create function schools_private.attendance_is_staff(t uuid) returns boolean language sql stable set search_path='' as $$
 select schools_private.has_role(t,array['owner','principal','vice_principal','administrator']::public.school_role[])
$$;
create function schools_private.attendance_owns_lesson(t uuid,c uuid,teacher uuid) returns boolean language sql stable set search_path='' as $$
 select schools_private.has_role(t,array['teacher']::public.school_role[]) and teacher=(select auth.uid())
   and exists(select 1 from schools_private.teacher_classes q where q.school_id=t and q.class_id=c and q.teacher_user_id=teacher)
$$;
create function schools_private.attendance_lessons(p_school_id uuid,p_day date,p_class_id uuid,p_subject_id uuid,p_branch_id uuid) returns jsonb language plpgsql stable security definer set search_path='' as $$
declare staff boolean:=schools_private.attendance_is_staff(p_school_id);
begin
 if not staff and not schools_private.has_role(p_school_id,array['teacher']::public.school_role[]) then raise exception 'Attendance access not authorized' using errcode='42501'; end if;
 if p_day is null or not isfinite(p_day) then raise exception 'Choose a valid UTC attendance date' using errcode='22023'; end if;
 return (select coalesce(jsonb_agg(to_jsonb(q) order by q.begins_at,q.id),'[]') from (
   select l.id,l.class_id,c.name as class_name,l.subject_id,s.name as subject_name,l.begins_at,l.ends_at
   from public.school_lessons l join public.school_classes c on c.school_id=l.school_id and c.id=l.class_id
    join public.school_subjects s on s.school_id=l.school_id and s.id=l.subject_id
   where l.school_id=p_school_id and l.begins_at>=p_day::timestamp at time zone 'UTC'
    and l.begins_at<(p_day+1)::timestamp at time zone 'UTC'
    and (p_class_id is null or l.class_id=p_class_id) and (p_subject_id is null or l.subject_id=p_subject_id)
    and (p_branch_id is null or c.branch_id=p_branch_id)
    and (staff or schools_private.attendance_owns_lesson(l.school_id,l.class_id,l.teacher_user_id))
   order by l.begins_at,l.id
 ) q);
end $$;
create function schools_private.lesson_attendance_roster(p_school_id uuid,p_lesson_id uuid,p_limit integer,p_offset integer) returns jsonb language plpgsql stable security definer set search_path='' as $$
declare l public.school_lessons;
begin
 if coalesce(p_limit,0) not between 1 and 100 or coalesce(p_offset,-1) not between 0 and 1000000 then raise exception 'Invalid attendance roster page' using errcode='22023'; end if;
 select * into l from public.school_lessons where school_id=p_school_id and id=p_lesson_id;
 if not found or not (schools_private.attendance_is_staff(p_school_id) or schools_private.attendance_owns_lesson(l.school_id,l.class_id,l.teacher_user_id)) then
   raise exception 'Lesson attendance not authorized' using errcode='42501';
 end if;
 return (select coalesce(jsonb_agg(to_jsonb(q) order by lower(q.display_name),q.student_id),'[]') from (
  select s.id as student_id,s.display_name,s.student_number,a.status from public.school_students s
   left join schools_private.lesson_attendance a on a.school_id=s.school_id and a.student_id=s.id and a.lesson_id=l.id
   where s.school_id=l.school_id and s.class_id=l.class_id
   order by lower(s.display_name),s.id limit p_limit offset p_offset
 ) q);
end $$;
create function schools_private.mark_lesson_attendance(p_school_id uuid,p_lesson_id uuid,p_student_id uuid,p_status text) returns uuid language plpgsql security definer set search_path='' as $$
declare l public.school_lessons; mark_id uuid; staff boolean:=schools_private.attendance_is_staff(p_school_id);
begin
 if not staff and not schools_private.has_role(p_school_id,array['teacher']::public.school_role[]) then raise exception 'Lesson attendance not authorized' using errcode='42501'; end if;
 if p_status is null or p_status not in ('present','absent','late','excused') then raise exception 'Invalid lesson attendance status' using errcode='22023'; end if;
 select * into l from public.school_lessons where school_id=p_school_id and id=p_lesson_id for share;
 if not found or not (staff or schools_private.attendance_owns_lesson(l.school_id,l.class_id,l.teacher_user_id)) then
   raise exception 'Lesson attendance not authorized' using errcode='42501';
 end if;
 if not staff then
   perform 1 from schools_private.teacher_classes t where t.school_id=l.school_id and t.class_id=l.class_id and t.teacher_user_id=auth.uid() for key share;
   if not found then raise exception 'Lesson attendance not authorized' using errcode='42501'; end if;
 end if;
 perform 1 from public.school_students s where s.school_id=l.school_id and s.class_id=l.class_id and s.id=p_student_id for share;
 if not found then raise exception 'Student is not in the lesson class' using errcode='42501'; end if;
 insert into schools_private.lesson_attendance as a(school_id,lesson_id,student_id,status,marked_by)
 values(l.school_id,l.id,p_student_id,p_status,auth.uid())
 on conflict(school_id,lesson_id,student_id) do update set status=excluded.status,marked_by=excluded.marked_by,updated_at=now()
 where a.status is distinct from excluded.status returning id into mark_id;
 if found then perform schools_private.log_write(p_school_id,'lesson.attendance.'||p_status,mark_id);
 else select id into mark_id from schools_private.lesson_attendance where school_id=p_school_id and lesson_id=p_lesson_id and student_id=p_student_id;
 end if;
 return mark_id;
end $$;
create function schools_private.protect_attended_lesson() returns trigger language plpgsql security definer set search_path='' as $$
begin
 if (new.class_id,new.subject_id) is distinct from (old.class_id,old.subject_id)
  and exists(select 1 from schools_private.lesson_attendance where school_id=old.school_id and lesson_id=old.id) then
   raise exception 'A lesson with attendance cannot change class or subject' using errcode='22023';
 end if;
 return new;
end $$;
create trigger schools_protect_attended_lesson before update of class_id,subject_id on public.school_lessons
 for each row execute function schools_private.protect_attended_lesson();
create function public.schools_attendance_lessons(p_school_id uuid,p_day date,p_class_id uuid default null,p_subject_id uuid default null,p_branch_id uuid default null) returns jsonb language sql stable set search_path='' as $$
 select schools_private.attendance_lessons(p_school_id,p_day,p_class_id,p_subject_id,p_branch_id)
$$;
create function public.schools_lesson_attendance(p_school_id uuid,p_lesson_id uuid,p_limit integer default 50,p_offset integer default 0) returns jsonb language sql stable set search_path='' as $$
 select schools_private.lesson_attendance_roster(p_school_id,p_lesson_id,p_limit,p_offset)
$$;
create function public.schools_mark_lesson_attendance(p_school_id uuid,p_lesson_id uuid,p_student_id uuid,p_status text) returns uuid language sql set search_path='' as $$
 select schools_private.mark_lesson_attendance(p_school_id,p_lesson_id,p_student_id,p_status)
$$;
revoke all on function schools_private.attendance_is_staff(uuid),schools_private.attendance_owns_lesson(uuid,uuid,uuid),schools_private.protect_attended_lesson() from public,anon,authenticated;
revoke all on function schools_private.attendance_lessons(uuid,date,uuid,uuid,uuid),schools_private.lesson_attendance_roster(uuid,uuid,integer,integer),schools_private.mark_lesson_attendance(uuid,uuid,uuid,text),public.schools_attendance_lessons(uuid,date,uuid,uuid,uuid),public.schools_lesson_attendance(uuid,uuid,integer,integer),public.schools_mark_lesson_attendance(uuid,uuid,uuid,text) from public,anon,authenticated;
grant execute on function schools_private.attendance_lessons(uuid,date,uuid,uuid,uuid),schools_private.lesson_attendance_roster(uuid,uuid,integer,integer),schools_private.mark_lesson_attendance(uuid,uuid,uuid,text),public.schools_attendance_lessons(uuid,date,uuid,uuid,uuid),public.schools_lesson_attendance(uuid,uuid,integer,integer),public.schools_mark_lesson_attendance(uuid,uuid,uuid,text) to authenticated;
-- Whole-day records remain visible to school administrators and families of the
-- relevant pupil. Teacher-only access goes through the scheduled lesson RPCs.
create function schools_private.can_read_daily_attendance(t uuid,pid uuid) returns boolean language sql stable security definer set search_path='' as $$
 select schools_private.attendance_is_staff(t)
  or exists(select 1 from public.school_students s where s.school_id=t and s.id=pid and (
    (schools_private.has_role(t,array['student']::public.school_role[]) and s.user_id=(select auth.uid()))
    or (schools_private.has_role(t,array['parent']::public.school_role[]) and exists(select 1 from schools_private.guardians g
        where g.school_id=t and g.student_id=pid and g.guardian_user_id=(select auth.uid())))))
$$;
revoke all on function schools_private.can_read_daily_attendance(uuid,uuid) from public,anon,authenticated;
grant execute on function schools_private.can_read_daily_attendance(uuid,uuid) to authenticated;
alter policy attendance_read on public.school_attendance using(schools_private.can_read_daily_attendance(school_id,student_id));
create or replace function schools_private.write_set_attendance(p_school_id uuid,p_student_id uuid,p_day date,p_status text) returns void
language plpgsql security definer set search_path='' as $$
begin
 if not schools_private.attendance_is_staff(p_school_id) then raise exception 'Daily attendance requires school administrator access' using errcode='42501'; end if;
 insert into public.school_attendance(school_id,student_id,day,status) values(p_school_id,p_student_id,p_day,p_status)
 on conflict(school_id,student_id,day) do update set status=excluded.status where public.school_attendance.status is distinct from excluded.status;
 if not found then raise exception 'Attendance unchanged'; end if;
 perform schools_private.log_write(p_school_id,'attendance.'||p_status,p_student_id);
end $$;

