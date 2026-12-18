begin;
create table schools_private.attendance_lock_settings (
 school_id uuid primary key references public.schools(id) on delete cascade,
 lock_days integer not null check(lock_days between 0 and 30)
);
alter table schools_private.attendance_lock_settings enable row level security;
revoke all on schools_private.attendance_lock_settings from public,anon,authenticated,service_role;

create function schools_private.lesson_attendance_deadline(p_school_id uuid,p_ends_at timestamptz)
returns timestamptz language sql stable security definer set search_path='' as $$
 select p_ends_at + coalesce((select x.lock_days from schools_private.attendance_lock_settings x
  where x.school_id=p_school_id),2)*interval '24 hours'
$$;
revoke all on function schools_private.lesson_attendance_deadline(uuid,timestamptz) from public,anon,authenticated,service_role;

create function schools_private.lesson_attendance_window_open(p_now timestamptz,p_starts_at timestamptz,p_lock_at timestamptz)
returns boolean language sql immutable set search_path='' as $$
 select p_now>=p_starts_at and p_now<p_lock_at
$$;
revoke all on function schools_private.lesson_attendance_window_open(timestamptz,timestamptz,timestamptz) from public,anon,authenticated,service_role;

create function public.schools_attendance_lock_setting(p_school_id uuid,p_lock_days integer default null)
returns jsonb language plpgsql security definer set search_path='' as $$
declare days integer;
begin
 if auth.uid() is null or not coalesce(schools_private.has_role(p_school_id,array['owner']::public.school_role[]),false) then
  raise exception 'Only the school owner can manage the attendance lock.' using errcode='42501';
 end if;
 if p_lock_days is not null then
  if p_lock_days not between 0 and 30 then raise exception 'Choose a whole number from 0 to 30 days.' using errcode='22023';end if;
  insert into schools_private.attendance_lock_settings as s(school_id,lock_days) values(p_school_id,p_lock_days)
   on conflict(school_id) do update set lock_days=excluded.lock_days where s.lock_days is distinct from excluded.lock_days;
  if found then perform schools_private.log_write(p_school_id,'lesson.attendance_lock_settings_saved',p_school_id);end if;
 end if;
 select x.lock_days into days from schools_private.attendance_lock_settings x where x.school_id=p_school_id;
 return jsonb_build_object('lock_days',coalesce(days,2));
end $$;
revoke all on function public.schools_attendance_lock_setting(uuid,integer) from public,anon,authenticated,service_role;
grant execute on function public.schools_attendance_lock_setting(uuid,integer) to authenticated;

create or replace function schools_private.attendance_lesson_workspace(p_school_id uuid,p_lesson_id uuid,p_status text,p_limit integer,p_offset integer)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare l public.school_lessons%rowtype; p schools_private.lesson_attendance_publications%rowtype;
 teacher boolean; staff boolean:=coalesce(schools_private.attendance_is_staff(p_school_id),false);
 now_at timestamptz:=statement_timestamp(); phase text; lock_at timestamptz;
begin
 if coalesce(p_limit,0) not between 1 and 100 or coalesce(p_offset,-1) not between 0 and 1000000
  or (p_status is not null and p_status not in ('present','absent','late','excused','unmarked')) then
  raise exception 'Invalid attendance roster filter or page' using errcode='22023';end if;
 select * into l from public.school_lessons where school_id=p_school_id and id=p_lesson_id;
 if not found then raise exception 'Lesson attendance not authorized' using errcode='42501';end if;
 teacher:=coalesce(schools_private.owns_exact_lesson(p_school_id,l.id,l.class_id,l.teacher_user_id,l.subject_id),false);
 if not (staff or teacher) then raise exception 'Lesson attendance not authorized' using errcode='42501';end if;
 select * into p from schools_private.lesson_attendance_publications where school_id=p_school_id and lesson_id=p_lesson_id;
 lock_at:=schools_private.lesson_attendance_deadline(p_school_id,l.ends_at);
 phase:=case when now_at<l.begins_at then 'upcoming' when now_at<l.ends_at then 'ongoing' else 'ended' end;
 return (with registers as materialized (
   select s.id student_id,s.display_name,s.student_number,a.status mark_status,a.teacher_draft,x.status corrected_status,
    schools_private.register_leave_covers(p_school_id,s.id,l.begins_at,p.published_at) leave_locked
   from public.school_students s
   left join schools_private.lesson_attendance a on a.school_id=s.school_id and a.lesson_id=l.id and a.student_id=s.id
   left join lateral (select o.status from schools_private.lesson_attendance_corrections o
    where o.school_id=s.school_id and o.lesson_id=l.id and o.student_id=s.id order by o.corrected_at desc,o.id desc limit 1) x on true
   where s.school_id=p_school_id and (case when p.published_at is null then s.class_id=l.class_id else s.id=any(p.pupil_ids) end)
  ), rows as materialized (
   select student_id,display_name,student_number,
    coalesce(corrected_status,schools_private.leave_adjusted_status(
      case when teacher_draft and not teacher and p.published_at is null then null else mark_status end,leave_locked),'unmarked') status,
    leave_locked, corrected_status is not null correction_applied,
    coalesce(teacher_draft and teacher and corrected_status is null and p.published_at is null,false) draft,
    coalesce(mark_status is not null and not teacher_draft,false) legacy_locked,
    (leave_locked or corrected_status is not null or p.published_at is not null or coalesce(mark_status is not null and not teacher_draft,false)) mark_locked,
    (leave_locked or corrected_status is not null or mark_status is not null) complete
   from registers
  ), page as materialized (
   select student_id,display_name,student_number,status,leave_locked,correction_applied,draft,legacy_locked,mark_locked from rows
   where p_status is null or status=p_status order by lower(display_name),student_id limit (p_limit+1) offset p_offset
  )
  select jsonb_build_object(
   'summary',(select schools_private.attendance_count_summary(count(*),
    count(*) filter(where status='present'),count(*) filter(where status='absent'),count(*) filter(where status='late'),
    count(*) filter(where status='excused'),count(*) filter(where status='unmarked')) from rows),
   'roster',coalesce((select jsonb_agg(to_jsonb(q) order by lower(q.display_name),q.student_id) from (
    select * from page order by lower(display_name),student_id limit p_limit
   ) q),'[]'::jsonb),
   'has_more',(select count(*)>p_limit from page),
   'publication',(select jsonb_build_object('status',case when p.published_at is not null then 'published'
      when phase='upcoming' then 'not_started' else 'draft' end,'phase',phase,'starts_at',l.begins_at,'ends_at',l.ends_at,
     'server_now',now_at,'lock_at',lock_at,'published_at',p.published_at,'remaining',count(*) filter(where not complete),
     'can_mark',teacher and schools_private.teacher_can_mark_attendance(p_school_id) and schools_private.lesson_attendance_window_open(now_at,l.begins_at,lock_at) and p.published_at is null,
     'can_publish',teacher and schools_private.teacher_can_mark_attendance(p_school_id) and phase<>'upcoming' and p.published_at is null and count(*)>0 and bool_and(complete),
     'can_correct',schools_private.may_correct_attendance(p_school_id) and phase<>'upcoming') from rows)
  )
 );
end $$;

create or replace function schools_private.mark_lesson_attendance(p_school_id uuid,p_lesson_id uuid,p_student_id uuid,p_status text)
returns uuid language plpgsql security definer set search_path='' as $$
declare l public.school_lessons%rowtype; mark_id uuid; now_at timestamptz; lock_at timestamptz;
begin
 if not coalesce(schools_private.has_role(p_school_id,array['teacher']::public.school_role[]),false) then
  raise exception 'Only the assigned teacher can save draft attendance' using errcode='42501';end if;
 if p_status is null or p_status not in ('present','absent','late','excused') then raise exception 'Invalid lesson attendance status' using errcode='22023';end if;
 if not schools_private.teacher_can_mark_attendance(p_school_id) then
  raise exception 'Your school owner disabled teacher attendance changes' using errcode='42501';end if;
 perform schools_private.lock_attendance_register(p_school_id,p_lesson_id);
 select * into l from public.school_lessons where school_id=p_school_id and id=p_lesson_id for share;
 if not found or not coalesce(schools_private.owns_exact_lesson(l.school_id,l.id,l.class_id,l.teacher_user_id,l.subject_id),false) then
  raise exception 'Lesson attendance not authorized' using errcode='42501';end if;
 if not schools_private.period_cover_for_actor(l.school_id,l.id,l.class_id,l.teacher_user_id,l.subject_id) then
  perform 1 from public.school_teacher_subjects t where t.school_id=l.school_id and t.class_id=l.class_id and t.subject_id=l.subject_id and t.teacher_user_id=auth.uid() for key share;
 if not found then raise exception 'Lesson attendance not authorized' using errcode='42501';end if;
 end if;
 if exists(select from schools_private.lesson_attendance_publications p where p.school_id=p_school_id and p.lesson_id=p_lesson_id) then
  raise exception 'This attendance register is already published.' using errcode='P0020';end if;
 lock_at:=schools_private.lesson_attendance_deadline(p_school_id,l.ends_at);
 now_at:=clock_timestamp();
 if not schools_private.lesson_attendance_window_open(now_at,l.begins_at,lock_at) then raise exception 'Draft attendance can only be marked from the lesson start until the attendance lock deadline.' using errcode='P0019';end if;
 perform 1 from public.school_students s where s.school_id=l.school_id and s.class_id=l.class_id and s.id=p_student_id for share;
 if not found then raise exception 'Student is not in the lesson class' using errcode='42501';end if;
 perform schools_private.student_leave_lock(p_school_id,p_student_id);
 if schools_private.student_leave_covers(p_school_id,p_student_id,l.begins_at) then
  raise exception 'This period is locked because student leave was approved.' using errcode='P0018';end if;
 if exists(select from schools_private.lesson_attendance_corrections o where o.school_id=p_school_id and o.lesson_id=p_lesson_id and o.student_id=p_student_id)
  or exists(select from schools_private.lesson_attendance a where a.school_id=p_school_id and a.lesson_id=p_lesson_id and a.student_id=p_student_id and not a.teacher_draft) then
  raise exception 'This mark has been finalised. Ask an owner or administrator to correct it.' using errcode='P0020';end if;
 if clock_timestamp()>=lock_at then raise exception 'The attendance editing deadline has passed.' using errcode='P0019';end if;
 insert into schools_private.lesson_attendance as a(school_id,lesson_id,student_id,status,marked_by,teacher_draft)
 values(l.school_id,l.id,p_student_id,p_status,auth.uid(),true)
 on conflict(school_id,lesson_id,student_id) do update set status=excluded.status,marked_by=excluded.marked_by,updated_at=now()
 where a.teacher_draft and a.status is distinct from excluded.status returning id into mark_id;
 if found then perform schools_private.log_write(p_school_id,'lesson.attendance_draft.'||p_status,mark_id);
 else select id into mark_id from schools_private.lesson_attendance where school_id=p_school_id and lesson_id=p_lesson_id and student_id=p_student_id;
 end if;
 return mark_id;
end $$;
notify pgrst,'reload schema';
commit;
