begin;

create function schools_private.teacher_panel_codes() returns text[]
language sql immutable set search_path='' as $$
 select array['classes','students','attendance','timetable','learning','exams','academic_settings',
  'academic_reports','staff_time','library','calendar_progression','canteen','transport','payroll','family_services','staff_leave']::text[]
$$;
revoke all on function schools_private.teacher_panel_codes() from public,anon,authenticated;

-- Panel preferences are a second, restrictive layer. They do not grant a role,
-- widen existing data permissions, or change permissions of non-teacher roles.
create table schools_private.teacher_panel_preferences (
 school_id uuid not null,
 teacher_user_id uuid not null,
 teacher_role public.school_role generated always as ('teacher'::public.school_role) stored,
 panels text[] not null check(panels <@ schools_private.teacher_panel_codes()),
 can_mark_attendance boolean not null default true,
 primary key(school_id,teacher_user_id),
 foreign key(school_id,teacher_user_id,teacher_role) references
  public.school_memberships(school_id,user_id,role) on delete cascade
);
alter table schools_private.teacher_panel_preferences enable row level security;
revoke all on schools_private.teacher_panel_preferences from public,anon,authenticated;

create function schools_private.teacher_panel_access(p_school_id uuid,p_teacher_id uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare actor uuid:=auth.uid(); target uuid:=coalesce(p_teacher_id,actor); result jsonb;
begin
 if actor is null or not (
   coalesce(schools_private.has_role(p_school_id,array['owner']::public.school_role[]),false)
   or (target=actor and coalesce(schools_private.has_role(p_school_id,array['teacher']::public.school_role[]),false))
 ) then raise exception 'Teacher access settings are not available' using errcode='42501';end if;
 if not exists(select from public.school_memberships m where m.school_id=p_school_id and m.user_id=target
                and m.role='teacher'::public.school_role and m.active) then
  raise exception 'Teacher access settings are not available' using errcode='42501';end if;
 select jsonb_build_object('panels',p.panels,'can_mark_attendance',p.can_mark_attendance)
 into result from schools_private.teacher_panel_preferences p
 where p.school_id=p_school_id and p.teacher_user_id=target;
 return coalesce(result,jsonb_build_object('panels',schools_private.teacher_panel_codes(),'can_mark_attendance',true));
end $$;

create function schools_private.set_teacher_panel_access(p_school_id uuid,p_teacher_id uuid,p_panels text[],p_can_mark_attendance boolean)
returns jsonb language plpgsql security definer set search_path='' as $$
declare known text[]:=schools_private.teacher_panel_codes(); normalized text[];
begin
 if not coalesce(schools_private.has_role(p_school_id,array['owner']::public.school_role[]),false) then
  raise exception 'Only the school owner can change teacher access' using errcode='42501';end if;
 if p_panels is null or p_can_mark_attendance is null or coalesce(array_ndims(p_panels),1)<>1
  or cardinality(p_panels)>cardinality(known) or not (p_panels <@ known) then
  raise exception 'Choose supported teacher panels' using errcode='22023';end if;
 if exists(select 1 from unnest(p_panels) x where x is null) then
  raise exception 'Choose supported teacher panels' using errcode='22023';end if;
 perform 1 from public.school_memberships m where m.school_id=p_school_id and m.user_id=p_teacher_id
  and m.role='teacher'::public.school_role and m.active for share;
 if not found then raise exception 'Teacher access settings are not available' using errcode='42501';end if;
 normalized:=array(select x from unnest(known) x where x=any(p_panels));
 insert into schools_private.teacher_panel_preferences as p(school_id,teacher_user_id,panels,can_mark_attendance)
 values(p_school_id,p_teacher_id,normalized,p_can_mark_attendance)
 on conflict(school_id,teacher_user_id) do update set panels=excluded.panels,can_mark_attendance=excluded.can_mark_attendance
 where (p.panels,p.can_mark_attendance) is distinct from (excluded.panels,excluded.can_mark_attendance);
 if found then perform schools_private.log_write(p_school_id,'teacher.panel_access.updated',p_teacher_id);end if;
 return jsonb_build_object('panels',normalized,'can_mark_attendance',p_can_mark_attendance);
end $$;

create function public.schools_teacher_panel_access(p_school_id uuid,p_teacher_id uuid default null)
returns jsonb language sql stable security invoker set search_path='' as $$
 select schools_private.teacher_panel_access(p_school_id,p_teacher_id)
$$;
create function public.schools_set_teacher_panel_access(p_school_id uuid,p_teacher_id uuid,p_panels text[],p_can_mark_attendance boolean default true)
returns jsonb language sql security invoker set search_path='' as $$
 select schools_private.set_teacher_panel_access(p_school_id,p_teacher_id,p_panels,p_can_mark_attendance)
$$;
revoke all on function schools_private.teacher_panel_access(uuid,uuid),
 schools_private.set_teacher_panel_access(uuid,uuid,text[],boolean),public.schools_teacher_panel_access(uuid,uuid),
 public.schools_set_teacher_panel_access(uuid,uuid,text[],boolean) from public,anon,authenticated;
grant execute on function schools_private.teacher_panel_access(uuid,uuid),
 schools_private.set_teacher_panel_access(uuid,uuid,text[],boolean),public.schools_teacher_panel_access(uuid,uuid),
 public.schools_set_teacher_panel_access(uuid,uuid,text[],boolean) to authenticated;

create function schools_private.teacher_can_mark_attendance(t uuid)
returns boolean language sql stable set search_path='' as $$
 select coalesce((select p.can_mark_attendance from schools_private.teacher_panel_preferences p
  where p.school_id=t and p.teacher_user_id=(select auth.uid())),true)
$$;
revoke all on function schools_private.teacher_can_mark_attendance(uuid) from public,anon,authenticated;

-- Maintain the established assignment/time/lock checks and independently
-- restrict teacher attendance writes and publication when the owner opts out.
create or replace function schools_private.mark_lesson_attendance(p_school_id uuid,p_lesson_id uuid,p_student_id uuid,p_status text)
returns uuid language plpgsql security definer set search_path='' as $$
declare l public.school_lessons%rowtype; mark_id uuid; now_at timestamptz;
begin
 if not coalesce(schools_private.has_role(p_school_id,array['teacher']::public.school_role[]),false) then
  raise exception 'Only the assigned teacher can save draft attendance' using errcode='42501';end if;
 if p_status is null or p_status not in ('present','absent','late','excused') then raise exception 'Invalid lesson attendance status' using errcode='22023';end if;
 if not schools_private.teacher_can_mark_attendance(p_school_id) then
  raise exception 'Your school owner disabled teacher attendance changes' using errcode='42501';end if;
 perform schools_private.lock_attendance_register(p_school_id,p_lesson_id);
 select * into l from public.school_lessons where school_id=p_school_id and id=p_lesson_id for share;
 if not found or not coalesce(schools_private.attendance_owns_subject_lesson(l.school_id,l.class_id,l.teacher_user_id,l.subject_id),false) then
  raise exception 'Lesson attendance not authorized' using errcode='42501';end if;
 perform 1 from public.school_teacher_subjects t where t.school_id=l.school_id and t.class_id=l.class_id and t.subject_id=l.subject_id and t.teacher_user_id=auth.uid() for key share;
 if not found then raise exception 'Lesson attendance not authorized' using errcode='42501';end if;
 if exists(select from schools_private.lesson_attendance_publications p where p.school_id=p_school_id and p.lesson_id=p_lesson_id) then
  raise exception 'This attendance register is already published.' using errcode='P0020';end if;
 now_at:=clock_timestamp();
 if now_at<l.begins_at or now_at>=l.ends_at then raise exception 'Draft attendance can only be marked while the scheduled lesson is in progress.' using errcode='P0019';end if;
 perform 1 from public.school_students s where s.school_id=l.school_id and s.class_id=l.class_id and s.id=p_student_id for share;
 if not found then raise exception 'Student is not in the lesson class' using errcode='42501';end if;
 perform schools_private.student_leave_lock(p_school_id,p_student_id);
 if schools_private.student_leave_covers(p_school_id,p_student_id,l.begins_at) then
  raise exception 'This period is locked because student leave was approved.' using errcode='P0018';end if;
 if exists(select from schools_private.lesson_attendance_corrections o where o.school_id=p_school_id and o.lesson_id=p_lesson_id and o.student_id=p_student_id)
  or exists(select from schools_private.lesson_attendance a where a.school_id=p_school_id and a.lesson_id=p_lesson_id and a.student_id=p_student_id and not a.teacher_draft) then
  raise exception 'This mark has been finalised. Ask an owner or administrator to correct it.' using errcode='P0020';end if;
 if clock_timestamp()>=l.ends_at then raise exception 'The lesson has ended. Draft marks can no longer be edited.' using errcode='P0019';end if;
 insert into schools_private.lesson_attendance as a(school_id,lesson_id,student_id,status,marked_by,teacher_draft)
 values(l.school_id,l.id,p_student_id,p_status,auth.uid(),true)
 on conflict(school_id,lesson_id,student_id) do update set status=excluded.status,marked_by=excluded.marked_by,updated_at=now()
 where a.teacher_draft and a.status is distinct from excluded.status returning id into mark_id;
 if found then perform schools_private.log_write(p_school_id,'lesson.attendance_draft.'||p_status,mark_id);
 else select id into mark_id from schools_private.lesson_attendance where school_id=p_school_id and lesson_id=p_lesson_id and student_id=p_student_id;
 end if;
 return mark_id;
end $$;

create or replace function schools_private.publish_lesson_attendance(p_school_id uuid,p_lesson_id uuid)
returns jsonb language plpgsql security definer set search_path='' as $$
declare l public.school_lessons%rowtype; pupils uuid[]; published timestamptz;
begin
 if not coalesce(schools_private.has_role(p_school_id,array['teacher']::public.school_role[]),false) then
  raise exception 'Only the assigned teacher can publish attendance' using errcode='42501';end if;
 if not schools_private.teacher_can_mark_attendance(p_school_id) then
  raise exception 'Your school owner disabled teacher attendance changes' using errcode='42501';end if;
 perform schools_private.lock_attendance_register(p_school_id,p_lesson_id);
 select * into l from public.school_lessons where school_id=p_school_id and id=p_lesson_id for share;
 if not found or not coalesce(schools_private.attendance_owns_subject_lesson(l.school_id,l.class_id,l.teacher_user_id,l.subject_id),false) then
  raise exception 'Lesson attendance not authorized' using errcode='42501';end if;
 -- Match canonical class-to-subject lock ordering and serialize with enrolment.
 perform 1 from public.school_classes where school_id=l.school_id and id=l.class_id for update;
 perform 1 from public.school_teacher_subjects t where t.school_id=l.school_id and t.class_id=l.class_id and t.subject_id=l.subject_id and t.teacher_user_id=auth.uid() for key share;
 if not found then raise exception 'Lesson attendance not authorized' using errcode='42501';end if;
 if clock_timestamp()<l.begins_at then raise exception 'The lesson has not started.' using errcode='P0019';end if;
 select published_at into published from schools_private.lesson_attendance_publications where school_id=p_school_id and lesson_id=p_lesson_id;
 if found then return jsonb_build_object('published',true,'published_at',published);end if;
 select array_agg(s.id order by s.id) into pupils from public.school_students s where s.school_id=l.school_id and s.class_id=l.class_id;
 if pupils is null then raise exception 'No students are enrolled in this lesson.' using errcode='P0020';end if;
 perform schools_private.student_leave_lock(p_school_id,pupil) from unnest(pupils) pupil order by pupil;
 if exists(select from unnest(pupils) pupil where not (
    schools_private.student_leave_covers(p_school_id,pupil,l.begins_at)
    or exists(select from schools_private.lesson_attendance a where a.school_id=p_school_id and a.lesson_id=p_lesson_id and a.student_id=pupil)
    or exists(select from schools_private.lesson_attendance_corrections o where o.school_id=p_school_id and o.lesson_id=p_lesson_id and o.student_id=pupil))) then
  raise exception 'Mark all enrolled students or wait for leave approval before publishing.' using errcode='P0020';end if;
 insert into schools_private.lesson_attendance_publications(school_id,lesson_id,pupil_ids,published_by)
 values(p_school_id,p_lesson_id,pupils,auth.uid()) returning published_at into published;
 perform schools_private.log_write(p_school_id,'lesson.attendance_published',p_lesson_id);
 return jsonb_build_object('published',true,'published_at',published);
end $$;

create or replace function schools_private.attendance_lesson_workspace(p_school_id uuid,p_lesson_id uuid,p_status text,p_limit integer,p_offset integer)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare l public.school_lessons%rowtype; p schools_private.lesson_attendance_publications%rowtype;
 teacher boolean; staff boolean:=coalesce(schools_private.attendance_is_staff(p_school_id),false);
 now_at timestamptz:=statement_timestamp(); phase text;
begin
 if coalesce(p_limit,0) not between 1 and 100 or coalesce(p_offset,-1) not between 0 and 1000000
  or (p_status is not null and p_status not in ('present','absent','late','excused','unmarked')) then
  raise exception 'Invalid attendance roster filter or page' using errcode='22023';end if;
 select * into l from public.school_lessons where school_id=p_school_id and id=p_lesson_id;
 if not found then raise exception 'Lesson attendance not authorized' using errcode='42501';end if;
 teacher:=coalesce(schools_private.attendance_owns_subject_lesson(p_school_id,l.class_id,l.teacher_user_id,l.subject_id),false);
 if not (staff or teacher) then raise exception 'Lesson attendance not authorized' using errcode='42501';end if;
 select * into p from schools_private.lesson_attendance_publications where school_id=p_school_id and lesson_id=p_lesson_id;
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
     'server_now',now_at,'published_at',p.published_at,'remaining',count(*) filter(where not complete),
     'can_mark',teacher and schools_private.teacher_can_mark_attendance(p_school_id) and phase='ongoing' and p.published_at is null,
     'can_publish',teacher and schools_private.teacher_can_mark_attendance(p_school_id) and phase<>'upcoming' and p.published_at is null and count(*)>0 and bool_and(complete),
     'can_correct',schools_private.may_correct_attendance(p_school_id) and phase<>'upcoming') from rows)
  )
 );
end $$;

-- The teacher directory joins only a teacher's current class responsibilities, even
-- for a teacher with other roles that independently grant broader roster access.
create function schools_private.teacher_student_directory(p_school_id uuid,p_branch_id uuid,p_limit integer,p_offset integer)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare actor uuid:=auth.uid(); result jsonb;
begin
 if actor is null or not coalesce(schools_private.has_role(p_school_id,array['teacher']::public.school_role[]),false)
  or exists(select from schools_private.teacher_panel_preferences p where p.school_id=p_school_id
    and p.teacher_user_id=actor and not ('students'=any(p.panels))) then
  raise exception 'Teacher student directory is not available' using errcode='42501';end if;
 if p_limit is null or p_limit not between 1 and 100 or p_offset is null or p_offset not between 0 and 1000000 then
  raise exception 'Invalid directory pagination' using errcode='22023';end if;
 if p_branch_id is not null and not exists(select from public.school_branches b where b.school_id=p_school_id and b.id=p_branch_id) then
  raise exception 'Class branch not found' using errcode='22023';end if;
 select coalesce(jsonb_agg(jsonb_build_object('id',q.id,'display_name',q.display_name,'student_number',q.student_number,
   'class_id',q.class_id,'class_name',q.class_name) order by lower(q.display_name),q.id),'[]'::jsonb)
 into result from (
   select s.id,s.display_name,s.student_number,c.id class_id,c.name class_name
   from schools_private.current_teacher_classes tc
   join public.school_classes c on c.school_id=tc.school_id and c.id=tc.class_id
   join public.school_students s on s.school_id=c.school_id and s.class_id=c.id
   where tc.school_id=p_school_id and tc.teacher_user_id=actor and (p_branch_id is null or c.branch_id=p_branch_id)
   order by lower(s.display_name),s.id limit p_limit offset p_offset
 ) q;
 return result;
end $$;

create function public.schools_teacher_student_directory(p_school_id uuid,p_branch_id uuid default null,p_limit integer default 51,p_offset integer default 0)
returns jsonb language sql stable security invoker set search_path='' as $$
 select schools_private.teacher_student_directory(p_school_id,p_branch_id,p_limit,p_offset)
$$;
revoke all on function schools_private.teacher_student_directory(uuid,uuid,integer,integer),
 public.schools_teacher_student_directory(uuid,uuid,integer,integer) from public,anon,authenticated;
grant execute on function schools_private.teacher_student_directory(uuid,uuid,integer,integer),
 public.schools_teacher_student_directory(uuid,uuid,integer,integer) to authenticated;

-- Class subjects are tagged relative to the signed-in teacher without exposing
-- any other teacher's account identity.
create function schools_private.teacher_class_subjects(p_school_id uuid,p_class_id uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare actor uuid:=auth.uid();
begin
 if actor is null or not coalesce(schools_private.academic_teacher(p_school_id,p_class_id),false)
  or exists(select from schools_private.teacher_panel_preferences p where p.school_id=p_school_id
    and p.teacher_user_id=actor and not ('classes'=any(p.panels))) then
  raise exception 'Teacher class subjects are not available' using errcode='42501';end if;
 return (
  select coalesce(jsonb_agg(jsonb_build_object('subject_id',cs.subject_id,'is_mine',exists(
    select from public.school_teacher_subjects link
    where link.school_id=cs.school_id and link.class_id=cs.class_id and link.subject_id=cs.subject_id
      and link.teacher_user_id=actor
  )) order by cs.subject_id),'[]'::jsonb)
  from public.school_class_subjects cs where cs.school_id=p_school_id and cs.class_id=p_class_id
 );
end $$;

create function public.schools_teacher_class_subjects(p_school_id uuid,p_class_id uuid)
returns jsonb language sql stable security invoker set search_path='' as $$
 select schools_private.teacher_class_subjects(p_school_id,p_class_id)
$$;
revoke all on function schools_private.teacher_class_subjects(uuid,uuid),public.schools_teacher_class_subjects(uuid,uuid) from public,anon,authenticated;
grant execute on function schools_private.teacher_class_subjects(uuid,uuid),public.schools_teacher_class_subjects(uuid,uuid) to authenticated;

commit;
