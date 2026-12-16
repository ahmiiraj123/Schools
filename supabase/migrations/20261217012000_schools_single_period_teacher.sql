begin;
create table schools_private.period_teacher_overrides(
 school_id uuid not null, lesson_id uuid not null, original_teacher uuid,
 teacher_user_id uuid not null, class_id uuid not null, subject_id uuid not null,
 begins_at timestamptz not null, ends_at timestamptz not null, room text not null,
 kind text not null check(kind in ('makeup','substitute')),
 primary key(school_id,lesson_id),
 foreign key(school_id,lesson_id) references public.school_lessons(school_id,id) on delete cascade deferrable initially deferred
);
alter table schools_private.period_teacher_overrides enable row level security;
revoke all on schools_private.period_teacher_overrides from public,anon,authenticated,service_role;

create function schools_private.period_cover_for_actor(t uuid,l uuid,c uuid,u uuid,s uuid)
returns boolean language sql stable security definer set search_path='' as $$
 select u=(select auth.uid()) and coalesce(schools_private.has_role(t,array['teacher']::public.school_role[]),false)
 and exists(select from schools_private.period_teacher_overrides a where
  (a.school_id,a.lesson_id,a.class_id,a.teacher_user_id,a.subject_id)=(t,l,c,u,s))
$$;
revoke all on function schools_private.period_cover_for_actor(uuid,uuid,uuid,uuid,uuid) from public,anon,authenticated,service_role;
grant execute on function schools_private.period_cover_for_actor(uuid,uuid,uuid,uuid,uuid) to authenticated;
create policy lesson_one_period_teacher_read on public.school_lessons for select to authenticated
 using (schools_private.period_cover_for_actor(school_id,id,class_id,teacher_user_id,subject_id));
create function schools_private.owns_exact_lesson(t uuid,l uuid,c uuid,u uuid,s uuid)
returns boolean language sql stable security definer set search_path='' as $$
 select coalesce(schools_private.attendance_owns_subject_lesson(t,c,u,s),false)
  or (schools_private.period_cover_for_actor(t,l,c,u,s) and not exists(
   select from schools_private.teacher_panel_preferences p where p.school_id=t and p.teacher_user_id=u and not('attendance'=any(p.panels))))
$$;
revoke all on function schools_private.owns_exact_lesson(uuid,uuid,uuid,uuid,uuid) from public,anon,authenticated,service_role;

create function schools_private.teacher_off_on(t uuid,u uuid,d date)
returns boolean language sql stable set search_path='' as $$
 select exists(select from public.school_leave_requests r join public.school_leave_decisions a on
  a.school_id=r.school_id and a.request_id=r.id and a.decision='approved'
  where r.school_id=t and r.employee_id=u and d between r.starts_on and r.ends_on)
$$;
revoke all on function schools_private.teacher_off_on(uuid,uuid,date) from public,anon,authenticated,service_role;

create function schools_private.period_cover_eligible(t uuid, original uuid, begins timestamptz, ends timestamptz, zone text, now_at timestamptz)
returns boolean language sql stable set search_path='' as $$
 select ends>now_at and (begins<(((now_at at time zone zone)::date+1)::timestamp at time zone zone)
  or schools_private.teacher_off_on(t,original,(begins at time zone zone)::date))
$$;
revoke all on function schools_private.period_cover_eligible(uuid,uuid,timestamptz,timestamptz,text,timestamptz) from public,anon,authenticated,service_role;

create function public.schools_save_period_teacher(p_school_id uuid,p_lesson_id uuid,p_teacher uuid,p_branch uuid default null,
 p_class uuid default null,p_subject uuid default null,p_begins timestamptz default null,p_minutes integer default null,
 p_room text default null,p_expected_teacher uuid default null)
returns uuid language plpgsql security definer set search_path='' as $$
declare l public.school_lessons%rowtype; original uuid; k text; zone text; now_at timestamptz;
begin
 if not coalesce(schools_private.planner_allowed(p_school_id),false) then raise exception 'Timetable manager access is required.' using errcode='42501';end if;
 perform pg_advisory_xact_lock(hashtextextended(p_school_id::text,8141));
 zone:=schools_private.planning_zone(p_school_id);
 if p_lesson_id is null then
  now_at:=clock_timestamp();
  if p_minutes is null or p_minutes not between 1 and 720 or p_begins is null or not isfinite(p_begins)
    or p_begins<now_at or p_room is null then raise exception 'Choose a future start, duration and available room.' using errcode='22023';end if;
  if not exists(select from public.school_classes c join public.school_class_subjects s on s.school_id=c.school_id and s.class_id=c.id
   where c.school_id=p_school_id and c.id=p_class and c.branch_id=p_branch and s.subject_id=p_subject) then
   raise exception 'This subject is not linked to the selected class and branch.' using errcode='22023';end if;
  if not exists(select from public.school_timetable_rooms r where r.school_id=p_school_id and r.branch_id=p_branch
   and r.room_key=lower(btrim(p_room)) and r.available) then raise exception 'Choose an available room in this branch.' using errcode='P0005';end if;
  l.school_id:=p_school_id;l.id:=gen_random_uuid();l.class_id:=p_class;l.subject_id:=p_subject;l.branch_id:=p_branch;
  l.begins_at:=p_begins;l.ends_at:=p_begins+make_interval(mins=>p_minutes);l.room:=lower(btrim(p_room));
  select x.teacher_user_id into original from public.school_teacher_subjects x where x.school_id=p_school_id and x.class_id=p_class and x.subject_id=p_subject;
  k:='makeup';
 else
  perform schools_private.lock_attendance_register(p_school_id,p_lesson_id);
  select * into l from public.school_lessons where school_id=p_school_id and id=p_lesson_id for update;
  if not found then raise exception 'Period not found in this school.' using errcode='42501';end if;
  if p_expected_teacher is distinct from l.teacher_user_id then raise exception 'The assigned teacher changed. Reload the period.' using errcode='40001';end if;
  if p_teacher=l.teacher_user_id then raise exception 'Choose a different teacher.' using errcode='22023';end if;
  select coalesce(x.original_teacher,l.teacher_user_id) into original from schools_private.period_teacher_overrides x where x.school_id=p_school_id and x.lesson_id=l.id;
  original:=coalesce(original,l.teacher_user_id);
  if not schools_private.period_cover_eligible(p_school_id,original,l.begins_at,l.ends_at,zone,clock_timestamp()) then
   raise exception 'Cover is available today or for a future period with approved staff leave.' using errcode='22023';end if;
  if exists(select from schools_private.lesson_attendance_publications p where p.school_id=p_school_id and p.lesson_id=l.id)
   or exists(select from schools_private.lesson_attendance a where a.school_id=p_school_id and a.lesson_id=l.id)
   or exists(select from schools_private.lesson_attendance_corrections x where x.school_id=p_school_id and x.lesson_id=l.id) then
   raise exception 'This register already has marks. The teacher was not changed.' using errcode='P0020';end if;
  k:='substitute';
 end if;
 if not exists(select from public.school_memberships m where m.school_id=p_school_id and m.user_id=p_teacher and m.role='teacher' and m.active)
  or schools_private.teacher_off_on(p_school_id,p_teacher,(l.begins_at at time zone zone)::date)
  or schools_private.teacher_off_on(p_school_id,p_teacher,((l.ends_at-interval '1 microsecond') at time zone zone)::date) then
  raise exception 'Choose an active teacher who is not on approved leave for this period.' using errcode='22023';end if;
 insert into schools_private.period_teacher_overrides(school_id,lesson_id,original_teacher,teacher_user_id,class_id,subject_id,begins_at,ends_at,room,kind)
 values(p_school_id,l.id,original,p_teacher,l.class_id,l.subject_id,l.begins_at,l.ends_at,l.room,k)
 on conflict(school_id,lesson_id) do update set teacher_user_id=excluded.teacher_user_id,kind=excluded.kind;
 if p_lesson_id is null then
  insert into public.school_lessons(school_id,id,class_id,subject_id,teacher_user_id,begins_at,ends_at,room)
   values(p_school_id,l.id,l.class_id,l.subject_id,p_teacher,l.begins_at,l.ends_at,l.room);
 else
  update public.school_lessons set teacher_user_id=p_teacher where school_id=p_school_id and id=l.id;
 end if;
 perform schools_private.log_write(p_school_id,'lesson.teacher_'||k,l.id);
 return l.id;
end $$;

create function public.schools_period_cover_options(p_school_id uuid,p_branch_id uuid default null)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare zone text; stamp timestamptz:=statement_timestamp();
begin
 if not coalesce(schools_private.planner_allowed(p_school_id),false) then raise exception 'Timetable manager access is required.' using errcode='42501';end if;
 zone:=schools_private.planning_zone(p_school_id);
 return jsonb_build_object('time_zone',zone,'periods',coalesce((select jsonb_agg(to_jsonb(p) order by p.begins_at,p.id) from (
  select l.id,l.begins_at,l.ends_at,l.room,c.name class_name,s.name subject_name,b.name branch_name,l.teacher_user_id,
   coalesce(d.display_name,'Assigned teacher') teacher_name,
   ((l.begins_at at time zone zone)::date>(stamp at time zone zone)::date) future_leave,
   (o.kind='substitute') covering,
   (exists(select from schools_private.lesson_attendance_publications x where x.school_id=l.school_id and x.lesson_id=l.id)
    or exists(select from schools_private.lesson_attendance x where x.school_id=l.school_id and x.lesson_id=l.id)
    or exists(select from schools_private.lesson_attendance_corrections x where x.school_id=l.school_id and x.lesson_id=l.id)) locked
  from public.school_lessons l
  join public.school_classes c on c.school_id=l.school_id and c.id=l.class_id
  join public.school_subjects s on s.school_id=l.school_id and s.id=l.subject_id
  join public.school_branches b on b.school_id=l.school_id and b.id=l.branch_id
  left join schools_private.period_teacher_overrides o on o.school_id=l.school_id and o.lesson_id=l.id
  left join public.school_staff_directory d on d.school_id=l.school_id and d.user_id=l.teacher_user_id
  where l.school_id=p_school_id and (p_branch_id is null or l.branch_id=p_branch_id)
   and schools_private.period_cover_eligible(p_school_id,coalesce(o.original_teacher,l.teacher_user_id),l.begins_at,l.ends_at,zone,stamp)
  order by l.begins_at,l.id limit 500
 ) p),'[]'::jsonb),
 'teachers',coalesce((select jsonb_agg(to_jsonb(t)) from schools_private.timetable_teachers(p_school_id,null) t where t.membership_active),'[]'::jsonb));
end $$;
revoke all on function public.schools_save_period_teacher(uuid,uuid,uuid,uuid,uuid,uuid,timestamptz,integer,text,uuid),
 public.schools_period_cover_options(uuid,uuid) from public,anon,authenticated,service_role;
grant execute on function public.schools_save_period_teacher(uuid,uuid,uuid,uuid,uuid,uuid,timestamptz,integer,text,uuid),
 public.schools_period_cover_options(uuid,uuid) to authenticated;

create function public.schools_my_period_cover(p_school_id uuid,p_branch_id uuid default null)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare zone text; visible uuid[];
begin
 if not coalesce(schools_private.has_role(p_school_id,array['teacher']::public.school_role[]),false)
 or exists(select from schools_private.teacher_panel_preferences p where p.school_id=p_school_id and p.teacher_user_id=auth.uid()
   and not('timetable'=any(p.panels))) then raise exception 'Teacher timetable access required.' using errcode='42501';end if;
 zone:=schools_private.planning_zone(p_school_id);
 visible:=schools_private.visible_rolling_branches(p_school_id,p_branch_id);
 return jsonb_build_object('time_zone',zone,'periods',coalesce((select jsonb_agg(to_jsonb(x) order by x.begins_at) from (
  select l.begins_at,l.ends_at,l.room,c.name class_name,s.name subject_name,b.name branch_name,o.kind
  from schools_private.period_teacher_overrides o join public.school_lessons l on l.school_id=o.school_id and l.id=o.lesson_id
  join public.school_classes c on c.school_id=l.school_id and c.id=l.class_id
  join public.school_subjects s on s.school_id=l.school_id and s.id=l.subject_id
  join public.school_branches b on b.school_id=l.school_id and b.id=l.branch_id
  where o.school_id=p_school_id and o.teacher_user_id=auth.uid() and l.teacher_user_id=auth.uid()
   and l.branch_id=any(visible) and l.ends_at>statement_timestamp()
  order by l.begins_at,l.id limit 200
 ) x),'[]'::jsonb));
end $$;
revoke all on function public.schools_my_period_cover(uuid,uuid) from public,anon,authenticated,service_role;
grant execute on function public.schools_my_period_cover(uuid,uuid) to authenticated;

create or replace function schools_private.guard_lesson_teacher()
returns trigger language plpgsql security definer set search_path to '' as $$
begin
 select c.branch_id into new.branch_id from public.school_classes c where c.school_id=new.school_id and c.id=new.class_id;
 if not found then raise exception 'Choose a class in this school' using errcode='22023'; end if;
 new.room:=lower(btrim(new.room));
 -- A branch move cascades through the FK without changing an already scheduled teacher.
 if tg_op='UPDATE' and (new.school_id,new.class_id,new.subject_id,new.teacher_user_id,new.begins_at,new.ends_at,new.room)
  is not distinct from (old.school_id,old.class_id,old.subject_id,old.teacher_user_id,old.begins_at,old.ends_at,old.room) then
  return new;
 end if;
 perform 1 from public.school_memberships m where m.school_id=new.school_id and m.user_id=new.teacher_user_id and m.role='teacher' and m.active for share;
 if not found then raise exception 'Choose an active teacher from this school' using errcode='42501'; end if;
 if exists(select from schools_private.period_teacher_overrides o where o.school_id=new.school_id and o.lesson_id=new.id) then
  if not exists(select from schools_private.period_teacher_overrides o where
   (o.school_id,o.lesson_id,o.class_id,o.subject_id,o.teacher_user_id,o.begins_at,o.ends_at,o.room)=
   (new.school_id,new.id,new.class_id,new.subject_id,new.teacher_user_id,new.begins_at,new.ends_at,new.room)) then
   raise exception 'Edit this one-period assignment through substitute scheduling.' using errcode='22023';end if;
  return new;
 end if;
 if not exists(select from public.school_teacher_subjects q where q.school_id=new.school_id and q.class_id=new.class_id and q.subject_id=new.subject_id and q.teacher_user_id=new.teacher_user_id for key share) then
  raise exception 'Link this teacher to the class subject in Teachers before scheduling.' using errcode='P0016';
 end if;
 return new;
end $$;

create or replace function schools_private.attendance_lessons(p_school_id uuid,p_day date,p_class_id uuid,p_subject_id uuid,p_branch_id uuid) returns jsonb language plpgsql stable security definer set search_path='' as $$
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
    and (staff or schools_private.owns_exact_lesson(l.school_id,l.id,l.class_id,l.teacher_user_id,l.subject_id))
   order by l.begins_at,l.id
 ) q);
end $$;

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
    and (staff or schools_private.owns_exact_lesson(l.school_id,l.id,l.class_id,l.teacher_user_id,l.subject_id))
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
 teacher:=coalesce(schools_private.owns_exact_lesson(p_school_id,l.id,l.class_id,l.teacher_user_id,l.subject_id),false);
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
 if not found or not coalesce(schools_private.owns_exact_lesson(l.school_id,l.id,l.class_id,l.teacher_user_id,l.subject_id),false) then
  raise exception 'Lesson attendance not authorized' using errcode='42501';end if;
 if not schools_private.period_cover_for_actor(l.school_id,l.id,l.class_id,l.teacher_user_id,l.subject_id) then
  perform 1 from public.school_teacher_subjects t where t.school_id=l.school_id and t.class_id=l.class_id and t.subject_id=l.subject_id and t.teacher_user_id=auth.uid() for key share;
 if not found then raise exception 'Lesson attendance not authorized' using errcode='42501';end if;
 end if;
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
 if not found or not coalesce(schools_private.owns_exact_lesson(l.school_id,l.id,l.class_id,l.teacher_user_id,l.subject_id),false) then
  raise exception 'Lesson attendance not authorized' using errcode='42501';end if;
 -- Match canonical class-to-subject lock ordering and serialize with enrolment.
 perform 1 from public.school_classes where school_id=l.school_id and id=l.class_id for update;
 if not schools_private.period_cover_for_actor(l.school_id,l.id,l.class_id,l.teacher_user_id,l.subject_id) then
  perform 1 from public.school_teacher_subjects t where t.school_id=l.school_id and t.class_id=l.class_id and t.subject_id=l.subject_id and t.teacher_user_id=auth.uid() for key share;
 if not found then raise exception 'Lesson attendance not authorized' using errcode='42501';end if;
 end if;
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

create or replace function schools_private.timetable_today(p_school_id uuid,p_branch_id uuid)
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
     ) or exists(
      select from schools_private.period_teacher_overrides o
      where o.school_id=c.school_id and o.class_id=c.id and o.teacher_user_id=actor
       and o.begins_at<day_end and o.ends_at>day_begin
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
   and (not teacher or (schools_private.attendance_owns_subject_lesson(l.school_id,l.class_id,l.teacher_user_id,l.subject_id) or schools_private.period_cover_for_actor(l.school_id,l.id,l.class_id,l.teacher_user_id,l.subject_id)))
 )
 select jsonb_build_object(
  'today',local_today,'time_zone',zone,'server_now',instant,
  'rolling_active',exists(select from scoped_classes),
  'periods',coalesce((select jsonb_agg(to_jsonb(p)-'id' order by p.begins_at,p.ends_at,p.id) from periods p),'[]'::jsonb)
 ) into result;
 return result;
end $$;

commit;
