begin;

-- The planning contract and the assignment both use this local-date overlap.
create function schools_private.cover_teacher_on_leave(t uuid,u uuid,b timestamptz,e timestamptz,zone text)
returns boolean language sql stable set search_path='' as $$
 select exists(select from public.school_leave_requests r
  join public.school_leave_decisions a on (a.school_id,a.request_id)=(r.school_id,r.id) and a.decision='approved'
  where r.school_id=t and r.employee_id=u
    and r.starts_on<=((e-interval '1 microsecond') at time zone zone)::date
    and r.ends_on>=(b at time zone zone)::date)
$$;

-- This does not grant a disabled attendance panel, nor a permanent teacher link.
create function schools_private.cover_teacher_available(t uuid,l uuid,current_teacher uuid,candidate uuid,b timestamptz,e timestamptz,zone text)
returns boolean language sql stable set search_path='' as $$
 select candidate is not null and candidate is distinct from current_teacher
  and exists(select from public.school_memberships m where m.school_id=t and m.user_id=candidate and m.role='teacher' and m.active)
  and not exists(select from schools_private.teacher_panel_preferences p where p.school_id=t and p.teacher_user_id=candidate
    and (p.can_mark_attendance is false or not coalesce('attendance'=any(p.panels),false)))
  and not schools_private.cover_teacher_on_leave(t,candidate,b,e,zone)
  and not exists(select from public.school_lessons x where x.school_id=t and x.teacher_user_id=candidate and x.id<>l
    and tstzrange(x.begins_at,x.ends_at,'[)') && tstzrange(b,e,'[)'))
$$;
revoke all on function schools_private.cover_teacher_on_leave(uuid,uuid,timestamptz,timestamptz,text),
 schools_private.cover_teacher_available(uuid,uuid,uuid,uuid,timestamptz,timestamptz,text) from public,anon,authenticated,service_role;

create or replace function public.schools_save_period_teacher(p_school_id uuid,p_lesson_id uuid,p_teacher uuid,p_branch uuid default null,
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
  if l.ends_at<=clock_timestamp() or not (
   schools_private.period_cover_eligible(p_school_id,original,l.begins_at,l.ends_at,zone,clock_timestamp())
   or schools_private.cover_teacher_on_leave(p_school_id,original,l.begins_at,l.ends_at,zone)
   or schools_private.cover_teacher_on_leave(p_school_id,l.teacher_user_id,l.begins_at,l.ends_at,zone)) then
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
 if p_lesson_id is not null and not schools_private.cover_teacher_available(
  p_school_id,l.id,l.teacher_user_id,p_teacher,l.begins_at,l.ends_at,zone) then
  raise exception 'This teacher is not available for this period or does not have attendance access.' using errcode='22023';end if;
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

create or replace function public.schools_period_cover_options(p_school_id uuid,p_branch_id uuid default null)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare zone text; stamp timestamptz:=statement_timestamp();
begin
 if not coalesce(schools_private.planner_allowed(p_school_id),false) then raise exception 'Timetable manager access is required.' using errcode='42501';end if;
 if p_branch_id is not null and not exists(select from public.school_branches b where b.school_id=p_school_id and b.id=p_branch_id) then
  raise exception 'Branch not available in this school.' using errcode='42501';end if;
 zone:=schools_private.planning_zone(p_school_id);
 return (with teachers as materialized (
  select t.user_id,t.display_name,t.email,t.membership_active,t.assigned
  from schools_private.timetable_teachers(p_school_id,null) t where t.membership_active
 ), selected as materialized (
  select l.id,l.begins_at,l.ends_at,l.room,c.name class_name,s.name subject_name,b.name branch_name,l.teacher_user_id,
   coalesce(d.display_name,'Assigned teacher') teacher_name,
   coalesce(prior.display_name,d.display_name,'Assigned teacher') original_teacher_name,
   (l.begins_at at time zone zone)::date>(stamp at time zone zone)::date future_leave,
   coalesce(o.kind='substitute',false) covering,
   leave_state.current_off needs_cover,
   leave_state.original_off approved_leave,
   (exists(select from schools_private.lesson_attendance_publications x where x.school_id=l.school_id and x.lesson_id=l.id)
    or exists(select from schools_private.lesson_attendance x where x.school_id=l.school_id and x.lesson_id=l.id)
    or exists(select from schools_private.lesson_attendance_corrections x where x.school_id=l.school_id and x.lesson_id=l.id)) locked
  from public.school_lessons l
  join public.school_classes c on c.school_id=l.school_id and c.id=l.class_id
  join public.school_subjects s on s.school_id=l.school_id and s.id=l.subject_id
  join public.school_branches b on b.school_id=l.school_id and b.id=l.branch_id
  left join schools_private.period_teacher_overrides o on o.school_id=l.school_id and o.lesson_id=l.id
  left join public.school_staff_directory d on d.school_id=l.school_id and d.user_id=l.teacher_user_id
  left join public.school_staff_directory prior on prior.school_id=l.school_id and prior.user_id=o.original_teacher
  cross join lateral (select
   schools_private.cover_teacher_on_leave(l.school_id,l.teacher_user_id,l.begins_at,l.ends_at,zone) current_off,
   schools_private.cover_teacher_on_leave(l.school_id,coalesce(o.original_teacher,l.teacher_user_id),l.begins_at,l.ends_at,zone) original_off) leave_state
  where l.school_id=p_school_id and (p_branch_id is null or l.branch_id=p_branch_id)
   and l.ends_at>stamp
   and ((l.begins_at at time zone zone)::date<=(stamp at time zone zone)::date or leave_state.current_off or leave_state.original_off)
  order by leave_state.current_off desc,l.begins_at,l.id limit 500
 ), periods as (
  select p.*,case when p.locked then '[]'::jsonb else
   coalesce((select jsonb_agg(t.user_id order by lower(coalesce(t.display_name,t.email,'')),t.user_id)
    from teachers t where schools_private.cover_teacher_available(p_school_id,p.id,p.teacher_user_id,t.user_id,p.begins_at,p.ends_at,zone)),'[]'::jsonb) end eligible_teacher_ids
  from selected p
 )
 select jsonb_build_object('time_zone',zone,
  'periods',coalesce((select jsonb_agg(to_jsonb(p) order by p.begins_at,p.id) from periods p),'[]'::jsonb),
  'teachers',coalesce((select jsonb_agg(to_jsonb(t) order by lower(coalesce(t.display_name,t.email,'')),t.user_id) from teachers t),'[]'::jsonb))
 );
end $$;
commit;
