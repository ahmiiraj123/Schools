begin;

-- Marks existing before this migration are visible legacy evidence.
alter table schools_private.lesson_attendance add column teacher_draft boolean not null default false;

create table schools_private.lesson_attendance_publications(
 school_id uuid not null,lesson_id uuid not null,pupil_ids uuid[] not null,
 published_by uuid references auth.users(id) on delete set null,published_at timestamptz not null default clock_timestamp(),
 primary key(school_id,lesson_id),foreign key(school_id,lesson_id) references public.school_lessons(school_id,id) on delete cascade
);
create table schools_private.lesson_attendance_corrections(
 id uuid primary key default gen_random_uuid(),school_id uuid not null,lesson_id uuid not null,student_id uuid not null,
 status text not null check(status in ('present','absent','late','excused')),previous_status text,
 reason text not null check(length(reason) between 1 and 500),actor_id uuid references auth.users(id) on delete set null,
 corrected_at timestamptz not null default clock_timestamp(),
 foreign key(school_id,lesson_id) references public.school_lessons(school_id,id) on delete cascade,
 foreign key(school_id,student_id) references public.school_students(school_id,id) on delete cascade
);
create index lesson_corrections_latest on schools_private.lesson_attendance_corrections(school_id,lesson_id,student_id,corrected_at desc,id desc);
alter table schools_private.lesson_attendance_publications enable row level security;
alter table schools_private.lesson_attendance_corrections enable row level security;
revoke all on schools_private.lesson_attendance_publications,schools_private.lesson_attendance_corrections from public,anon,authenticated;

create function schools_private.lock_attendance_register(t uuid,l uuid)
returns void language sql volatile set search_path='' as $$
 select pg_advisory_xact_lock(hashtextextended('lesson_register:'||t::text||':'||l::text,6242))
$$;
create function schools_private.may_correct_attendance(t uuid)
returns boolean language sql stable set search_path='' as $$
 select coalesce(schools_private.has_role(t,array['owner','administrator']::public.school_role[]),false)
$$;
create function schools_private.register_leave_covers(t uuid,pupil uuid,begins timestamptz,sealed_at timestamptz)
returns boolean language sql stable set search_path='' as $$
 select exists(select from schools_private.student_leave a where a.school_id=t and a.student_id=pupil
  and a.status='approved' and a.starts_at<=begins and begins<a.ends_at and (sealed_at is null or a.reviewed_at<=sealed_at))
$$;
revoke all on function schools_private.register_leave_covers(uuid,uuid,timestamptz,timestamptz) from public,anon,authenticated;
create function schools_private.visible_register_status(t uuid,lesson_id uuid,pupil uuid,begins timestamptz,mark text,draft boolean,sealed_at timestamptz)
returns text language sql stable set search_path='' as $$
 select coalesce((select o.status from schools_private.lesson_attendance_corrections o
   where o.school_id=t and o.lesson_id=visible_register_status.lesson_id and o.student_id=pupil
   order by o.corrected_at desc,o.id desc limit 1),
  schools_private.leave_adjusted_status(case when draft and sealed_at is null then null else mark end,
    schools_private.register_leave_covers(t,pupil,begins,sealed_at)))
$$;
revoke all on function schools_private.lock_attendance_register(uuid,uuid),schools_private.may_correct_attendance(uuid),
 schools_private.visible_register_status(uuid,uuid,uuid,timestamptz,text,boolean,timestamptz) from public,anon,authenticated;

create or replace function schools_private.mark_lesson_attendance(p_school_id uuid,p_lesson_id uuid,p_student_id uuid,p_status text)
returns uuid language plpgsql security definer set search_path='' as $$
declare l public.school_lessons%rowtype; mark_id uuid; now_at timestamptz;
begin
 if not coalesce(schools_private.has_role(p_school_id,array['teacher']::public.school_role[]),false) then
  raise exception 'Only the assigned teacher can save draft attendance' using errcode='42501';end if;
 if p_status is null or p_status not in ('present','absent','late','excused') then raise exception 'Invalid lesson attendance status' using errcode='22023';end if;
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

create function schools_private.publish_lesson_attendance(p_school_id uuid,p_lesson_id uuid)
returns jsonb language plpgsql security definer set search_path='' as $$
declare l public.school_lessons%rowtype; pupils uuid[]; published timestamptz;
begin
 if not coalesce(schools_private.has_role(p_school_id,array['teacher']::public.school_role[]),false) then
  raise exception 'Only the assigned teacher can publish attendance' using errcode='42501';end if;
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

create function schools_private.correct_lesson_attendance(p_school_id uuid,p_lesson_id uuid,p_student_id uuid,p_status text,p_reason text)
returns jsonb language plpgsql security definer set search_path='' as $$
declare l public.school_lessons%rowtype;p schools_private.lesson_attendance_publications%rowtype; prior text; correction_id uuid;
begin
 if not schools_private.may_correct_attendance(p_school_id) then
  raise exception 'Only a school owner or administrator can correct attendance' using errcode='42501';end if;
 if p_status is null or p_status not in ('present','absent','late','excused') or p_reason is null or length(btrim(p_reason)) not between 1 and 500 then
  raise exception 'A valid attendance mark and a correction reason are required.' using errcode='22023';end if;
 perform schools_private.lock_attendance_register(p_school_id,p_lesson_id);
 select * into l from public.school_lessons where school_id=p_school_id and id=p_lesson_id for share;
 if not found then raise exception 'Lesson attendance not authorized' using errcode='42501';end if;
 if clock_timestamp()<l.begins_at then raise exception 'The lesson has not started.' using errcode='P0019';end if;
 select * into p from schools_private.lesson_attendance_publications where school_id=p_school_id and lesson_id=p_lesson_id;
 if not exists(select from public.school_students s where s.school_id=p_school_id and s.id=p_student_id and
     (case when p.published_at is not null then s.id=any(p.pupil_ids) else (s.class_id=l.class_id or exists(
      select from schools_private.lesson_attendance a where a.school_id=p_school_id and a.lesson_id=p_lesson_id and a.student_id=s.id and not a.teacher_draft)) end)) then
  raise exception 'Student is not on this lesson register' using errcode='42501';end if;
 perform schools_private.student_leave_lock(p_school_id,p_student_id);
 select schools_private.visible_register_status(p_school_id,p_lesson_id,p_student_id,l.begins_at,a.status,a.teacher_draft,p.published_at)
 into prior from (select 1) x left join schools_private.lesson_attendance a on a.school_id=p_school_id and a.lesson_id=p_lesson_id and a.student_id=p_student_id;
 insert into schools_private.lesson_attendance_corrections(school_id,lesson_id,student_id,status,previous_status,reason,actor_id)
 values(p_school_id,p_lesson_id,p_student_id,p_status,prior,btrim(p_reason),auth.uid()) returning id into correction_id;
 perform schools_private.log_write(p_school_id,'lesson.attendance_corrected',correction_id);
 return jsonb_build_object('corrected',true);
end $$;

revoke all on function schools_private.publish_lesson_attendance(uuid,uuid),schools_private.correct_lesson_attendance(uuid,uuid,uuid,text,text) from public,anon,authenticated;
grant execute on function schools_private.publish_lesson_attendance(uuid,uuid),schools_private.correct_lesson_attendance(uuid,uuid,uuid,text,text) to authenticated;
create function public.schools_publish_lesson_attendance(p_school_id uuid,p_lesson_id uuid)
returns jsonb language sql security invoker set search_path='' as $$
 select schools_private.publish_lesson_attendance(p_school_id,p_lesson_id)
$$;
create function public.schools_correct_lesson_attendance(p_school_id uuid,p_lesson_id uuid,p_student_id uuid,p_status text,p_reason text)
returns jsonb language sql security invoker set search_path='' as $$
 select schools_private.correct_lesson_attendance(p_school_id,p_lesson_id,p_student_id,p_status,p_reason)
$$;
revoke all on function public.schools_publish_lesson_attendance(uuid,uuid),public.schools_correct_lesson_attendance(uuid,uuid,uuid,text,text) from public,anon,authenticated;
grant execute on function public.schools_publish_lesson_attendance(uuid,uuid),public.schools_correct_lesson_attendance(uuid,uuid,uuid,text,text) to authenticated;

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
     'can_mark',teacher and phase='ongoing' and p.published_at is null,
     'can_publish',teacher and phase<>'upcoming' and p.published_at is null and count(*)>0 and bool_and(complete),
     'can_correct',schools_private.may_correct_attendance(p_school_id) and phase<>'upcoming') from rows)
  )
 );
end $$;

-- Keep the legacy roster endpoint under the same visibility rules.
create or replace function schools_private.lesson_attendance_roster(p_school_id uuid,p_lesson_id uuid,p_limit integer,p_offset integer)
returns jsonb language sql stable security definer set search_path='' as $$
 select schools_private.attendance_lesson_workspace(p_school_id,p_lesson_id,null,p_limit,p_offset)->'roster'
$$;

create or replace function schools_private.attendance_subject_dashboard(p_school_id uuid,p_day date,p_branch_id uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare staff boolean:=coalesce(schools_private.attendance_is_staff(p_school_id),false);
begin
 if not staff and not coalesce(schools_private.has_role(p_school_id,array['teacher']::public.school_role[]),false) then
  raise exception 'Subject attendance dashboard access required' using errcode='42501';end if;
 if p_day is null or not isfinite(p_day)
  or (p_branch_id is not null and not exists(select from public.school_branches b where b.school_id=p_school_id and b.id=p_branch_id)) then
  raise exception 'Invalid subject attendance day or branch' using errcode='22023';end if;
 return (
  with lessons as materialized (
   select l.id,l.class_id,l.subject_id,s.name subject_name,l.begins_at,p.published_at,p.pupil_ids
   from public.school_lessons l
   join public.school_classes c on c.school_id=l.school_id and c.id=l.class_id
   join public.school_subjects s on s.school_id=l.school_id and s.id=l.subject_id
   left join schools_private.lesson_attendance_publications p on p.school_id=l.school_id and p.lesson_id=l.id
   where l.school_id=p_school_id and l.begins_at>=p_day::timestamp at time zone 'UTC'
    and l.begins_at<(p_day+1)::timestamp at time zone 'UTC'
    and (p_branch_id is null or c.branch_id=p_branch_id)
    and (staff or schools_private.attendance_owns_subject_lesson(l.school_id,l.class_id,l.teacher_user_id,l.subject_id))
  ), subject_list as materialized (
   select l.class_id,l.subject_id,l.subject_name from lessons l
   union
   select j.class_id,j.subject_id,s.name subject_name
   from public.school_class_subjects j
   join public.school_subjects s on s.school_id=j.school_id and s.id=j.subject_id
   join public.school_classes c on c.school_id=j.school_id and c.id=j.class_id
   where j.school_id=p_school_id and (p_branch_id is null or c.branch_id=p_branch_id)
    and (staff or schools_private.attendance_owns_subject_lesson(j.school_id,j.class_id,auth.uid(),j.subject_id))
  ), class_list as materialized (
   select c.id,c.name,c.academic_year,b.name branch_name
   from public.school_classes c join public.school_branches b on b.school_id=c.school_id and b.id=c.branch_id
   where c.school_id=p_school_id and (p_branch_id is null or c.branch_id=p_branch_id)
    and (staff or exists(select from subject_list l where l.class_id=c.id))
  ), pupil_periods as (
   select scoped.class_id,scoped.pupil_id,l.subject_id,
    schools_private.visible_register_status(p_school_id,l.id,scoped.pupil_id,l.begins_at,a.status,a.teacher_draft,l.published_at) status
   from (
    -- At publication, old classes keep their original pupils even after promotion.
    select l.class_id,pupil pupil_id,l.id lesson_id from lessons l cross join lateral unnest(l.pupil_ids) pupil
     join public.school_students s on s.school_id=p_school_id and s.id=pupil
    union all
    select s.class_id,s.id,l.id from public.school_students s join class_list c on c.id=s.class_id
    left join lessons l on l.class_id=s.class_id and l.published_at is null
    where s.school_id=p_school_id and (l.id is not null or not exists(
      select from lessons q where q.class_id=s.class_id and q.published_at is not null and s.id=any(q.pupil_ids)))
   ) scoped
   left join lessons l on l.id=scoped.lesson_id
   left join schools_private.lesson_attendance a on a.school_id=p_school_id and a.student_id=scoped.pupil_id and a.lesson_id=l.id
  ), per_pupil as (
   select class_id,subject_id,grouping(subject_id) class_total,grouping(class_id) school_total,
    case when bool_or(status='present') then 'present'
      when bool_or(status='late') then 'late'
      when bool_or(status is null) then 'unmarked'
      when bool_or(status='absent') then 'absent'
      else 'excused' end status
   from pupil_periods
   group by grouping sets ((pupil_id),(class_id,pupil_id),(class_id,subject_id,pupil_id))
  ), counted as materialized (
   select class_id,subject_id,class_total,school_total,count(*) total,
    count(*) filter(where status='present') present,
    count(*) filter(where status='absent') absent,
    count(*) filter(where status='late') late,
    count(*) filter(where status='excused') excused,
    count(*) filter(where status='unmarked') unmarked
   from per_pupil group by class_id,subject_id,class_total,school_total
  ), class_counts as materialized (
   select c.id,c.name,c.academic_year,c.branch_name,t.total,t.present,t.absent,t.late,t.excused,t.unmarked
   from class_list c left join counted t on t.class_id=c.id and t.class_total=1
  ), subject_counts as (
   select sl.class_id,jsonb_agg(jsonb_build_object('id',sl.subject_id,'name',sl.subject_name,
    'summary',schools_private.attendance_count_summary(coalesce(t.total,c.total),t.present,t.absent,t.late,t.excused,
      case when t.total is null then c.total else t.unmarked end))
    order by lower(sl.subject_name),sl.subject_id) subjects
   from subject_list sl join class_counts c on c.id=sl.class_id left join counted t on t.class_id=sl.class_id and t.subject_id=sl.subject_id and t.class_total=0
   group by sl.class_id
  )
  select jsonb_build_object(
   'summary',coalesce((select schools_private.attendance_count_summary(total,present,absent,late,excused,unmarked)
    from counted where school_total=1),schools_private.attendance_count_summary(0,0,0,0,0,0)),
   'classes',coalesce((select jsonb_agg(jsonb_build_object('id',c.id,'name',c.name,'branch_name',c.branch_name,'academic_year',c.academic_year,
    'summary',schools_private.attendance_count_summary(c.total,c.present,c.absent,c.late,c.excused,c.unmarked),
    'subjects',coalesce(s.subjects,'[]'::jsonb))
    order by lower(c.branch_name),lower(c.name),c.academic_year desc,c.id)
    from class_counts c left join subject_counts s on s.class_id=c.id),'[]'::jsonb)
  )
 );
end $$;

create or replace function schools_private.attendance_family_rollup(p_school_id uuid,p_day date,p_branch_id uuid,p_limit integer,p_offset integer)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare pupil boolean:=coalesce(schools_private.has_role(p_school_id,array['student']::public.school_role[]),false);
 guardian boolean:=coalesce(schools_private.has_role(p_school_id,array['parent']::public.school_role[]),false);
 caller uuid:=auth.uid();
begin
 if caller is null or not (pupil or guardian) then raise exception 'Family attendance access required' using errcode='42501';end if;
 if p_day is null or not isfinite(p_day) or coalesce(p_limit,0) not between 1 and 100 or coalesce(p_offset,-1) not between 0 and 1000000
  or (p_branch_id is not null and not exists(select from public.school_branches b where b.school_id=p_school_id and b.id=p_branch_id)) then
  raise exception 'Invalid family attendance day, branch or page' using errcode='22023';end if;
 return (
  with roster as materialized (
   select s.id student_id,s.display_name,s.student_number,s.class_id
   from public.school_students s join public.school_classes c on c.school_id=s.school_id and c.id=s.class_id
   where s.school_id=p_school_id and (p_branch_id is null or c.branch_id=p_branch_id)
    and ((pupil and s.user_id=caller) or (guardian and exists(select from schools_private.guardians g
       where g.school_id=s.school_id and g.student_id=s.id and g.guardian_user_id=caller)))
   order by lower(s.display_name),s.id limit (p_limit+1) offset p_offset
  ), statuses as (
   select r.student_id,r.display_name,r.student_number,r.class_id,
    case when count(x.status)=0 then coalesce(d.status,'unmarked')
      when bool_or(x.status='present') then 'present'
      when bool_or(x.status='late') then 'late'
      when bool_or(x.status is null) then 'unmarked'
      when bool_or(x.status='absent') then 'absent'
      else 'excused' end status
   from roster r
   left join lateral (
    select q.id,q.begins_at,reg.published_at from public.school_lessons q
    left join schools_private.lesson_attendance_publications reg on reg.school_id=q.school_id and reg.lesson_id=q.id
    where q.school_id=p_school_id and q.begins_at>=p_day::timestamp at time zone 'UTC' and q.begins_at<(p_day+1)::timestamp at time zone 'UTC'
     and (case when reg.published_at is null then q.class_id=r.class_id else r.student_id=any(reg.pupil_ids) end)
   ) l on true
   left join schools_private.lesson_attendance m on m.school_id=p_school_id and m.lesson_id=l.id and m.student_id=r.student_id
   cross join lateral (select schools_private.visible_register_status(p_school_id,l.id,r.student_id,l.begins_at,m.status,m.teacher_draft,l.published_at) status) x
   left join public.school_attendance d on d.school_id=p_school_id and d.student_id=r.student_id and d.day=p_day
   group by r.student_id,r.display_name,r.student_number,r.class_id,d.status
  )
  select jsonb_build_object('roster',coalesce((select jsonb_agg(to_jsonb(q) order by lower(q.display_name),q.student_id) from (
     select * from statuses order by lower(display_name),student_id limit p_limit
    ) q),'[]'::jsonb),'has_more',(select count(*)>p_limit from roster))
 );
end $$;

commit;
