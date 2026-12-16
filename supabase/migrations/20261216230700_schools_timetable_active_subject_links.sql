begin;
-- An unlinked subject is no longer a weekly requirement for that class. Published lessons are untouched.
create or replace function schools_private.preview_timetable_window(p_school_id uuid,p_branch_id uuid,p_week date,p_from date,p_until date)
returns jsonb language plpgsql stable security definer set search_path to '' as $$
declare cfg jsonb; v integer; zone text; mins integer; d1 time;d2 time;b1 time;b2 time;
 req record; pick record; slotlist jsonb:='[]'; missing jsonb:='[]'; windows jsonb; existing jsonb; already int; needed int; k int; scheduled int:=0; carried int:=0;
begin
 if not schools_private.planner_allowed(p_school_id) or not exists(select from public.school_branches where school_id=p_school_id and id=p_branch_id) then
  raise exception 'Branch timetable unavailable' using errcode='42501';
 end if;
 zone:=schools_private.planning_zone(p_school_id);
 if p_week is null or not isfinite(p_week) or extract(isodow from p_week)<>1
   or p_from is null or p_until is null or p_from<p_week or p_until>p_week+7 or p_from>=p_until
   or p_week<date_trunc('week',statement_timestamp() at time zone zone)::date
   or p_week>(statement_timestamp() at time zone zone)::date+180 then
  raise exception 'Choose a Monday within the next 180 days' using errcode='22023';
 end if;
 select schools_private.canonical_timetable_config(p_school_id,p_branch_id,config),version into cfg,v from public.school_timetable_plans where school_id=p_school_id and branch_id=p_branch_id;
 if cfg is null then raise exception 'Save this branch’s timetable settings first' using errcode='22023'; end if;
 if exists(select from jsonb_to_recordset(cfg->'qualifications') z(class_id uuid,subject_id uuid) group by z.class_id,z.subject_id having count(*)>1) then raise exception 'Assign only one teacher per class and subject in settings' using errcode='P0004'; end if;
 mins:=(cfg->>'minutes')::int; d1:=(cfg->>'start')::time;d2:=(cfg->>'end')::time;b1:=(cfg->>'break_start')::time;b2:=(cfg->>'break_end')::time;
 select coalesce(jsonb_agg(jsonb_build_object('begins_at',s.at,'ends_at',s.at+make_interval(mins=>mins),'weekday',i+1) order by s.at),'[]') into windows
 from generate_series(0,6) i
 cross join lateral(values(d1,coalesce(b1,d2)),(b2,d2)) as w(a,b)
 cross join lateral generate_series((((p_week+i)+w.a) at time zone zone),(((p_week+i)+w.b) at time zone zone)-make_interval(mins=>mins),make_interval(mins=>mins)) s(at)
 where p_week+i>=p_from and p_week+i<p_until and (i+1) in(select value::int from jsonb_array_elements_text(cfg->'days')) and s.at>=statement_timestamp();
 select coalesce(jsonb_agg(jsonb_build_object('class_id',l.class_id,'subject_id',l.subject_id,'teacher_user_id',l.teacher_user_id,
    'room',l.room,'branch_id',l.branch_id,'begins_at',l.begins_at,'ends_at',l.ends_at,'weekday',extract(isodow from l.begins_at at time zone zone)::int)),'[]') into existing
 from public.school_lessons l where l.school_id=p_school_id and l.begins_at<((p_week+7)::timestamp at time zone zone)
 and l.ends_at>(p_week::timestamp at time zone zone);
 for req in
  with available as (
   select x.class_id,x.subject_id,array_agg(distinct x.teacher_user_id order by x.teacher_user_id) as teachers
    from jsonb_to_recordset(cfg->'qualifications') x(class_id uuid,subject_id uuid,teacher_user_id uuid)
    join public.school_memberships m on m.school_id=p_school_id and m.user_id=x.teacher_user_id and m.role='teacher' and m.active
    group by x.class_id,x.subject_id
  )
  select r.*,c.name as class_name,lower(btrim(c.room_number)) as room,s.name as subject_name,a.teachers
  from jsonb_to_recordset(cfg->'requirements') r(class_id uuid,subject_id uuid,periods int)
  join public.school_class_subjects link on link.school_id=p_school_id and link.class_id=r.class_id and link.subject_id=r.subject_id
  left join public.school_classes c on c.school_id=p_school_id and c.branch_id=p_branch_id and c.id=r.class_id
  left join public.school_subjects s on s.school_id=p_school_id and s.id=r.subject_id
  left join available a on a.class_id=r.class_id and a.subject_id=r.subject_id
  order by cardinality(a.teachers) asc nulls first,r.periods desc,r.class_id,r.subject_id
 loop
  select least(req.periods,count(*)::int) into already from jsonb_to_recordset(existing) b(class_id uuid,subject_id uuid,begins_at timestamptz)
    where b.class_id=req.class_id and b.subject_id=req.subject_id and b.begins_at>=(p_from::timestamp at time zone zone) and b.begins_at<(p_until::timestamp at time zone zone);
  carried:=carried+already; needed:=req.periods-already;
  if needed<=0 then continue; end if;
  if req.class_name is null or not exists(select from public.school_class_subjects where school_id=p_school_id and class_id=req.class_id and subject_id=req.subject_id) then
   missing:=missing||jsonb_build_array(jsonb_build_object('class_id',req.class_id,'class_name',req.class_name,'subject_name',req.subject_name,'count',needed,'reason','Class subject is no longer assigned'));
   continue;
  end if;
  if not exists(select from public.school_timetable_rooms where school_id=p_school_id and branch_id=p_branch_id and available) or coalesce(cardinality(req.teachers),0)=0 then
   missing:=missing||jsonb_build_array(jsonb_build_object('class_id',req.class_id,'class_name',req.class_name,'subject_name',req.subject_name,'count',needed,
    'reason',case when coalesce(cardinality(req.teachers),0)=0 then 'No eligible active teacher' else 'No available rooms in this branch' end));
   continue;
  end if;
  for k in 1..needed loop
   with busy as materialized (
    select * from jsonb_to_recordset(existing||slotlist)
      as row(class_id uuid,subject_id uuid,teacher_user_id uuid,room text,branch_id uuid,begins_at timestamptz,ends_at timestamptz,weekday int)
   )
   select w.begins_at,w.ends_at,w.weekday,u.teacher,r.room_key as room into pick
   from jsonb_to_recordset(windows) w(begins_at timestamptz,ends_at timestamptz,weekday int)
   cross join unnest(req.teachers) u(teacher)
   cross join public.school_timetable_rooms r
   where r.school_id=p_school_id and r.branch_id=p_branch_id and r.available and not exists(
    select from busy
    where (busy.class_id=req.class_id or busy.teacher_user_id=u.teacher or (busy.branch_id=p_branch_id and busy.room=r.room_key))
      and busy.begins_at<w.ends_at and w.begins_at<busy.ends_at
   )
   order by (select count(*) from busy b
    where b.class_id=req.class_id and b.subject_id=req.subject_id and b.weekday=w.weekday),
    w.begins_at,(r.room_key is distinct from req.room),r.room_key,u.teacher limit 1;
   if not found then
    missing:=missing||jsonb_build_array(jsonb_build_object('class_id',req.class_id,'class_name',req.class_name,'subject_name',req.subject_name,'count',needed-k+1,'reason','No conflict-free time remains'));exit;
   end if;
   slotlist:=slotlist||jsonb_build_array(jsonb_build_object('class_id',req.class_id,'subject_id',req.subject_id,
    'teacher_user_id',pick.teacher,'class_name',req.class_name,'subject_name',req.subject_name,
    'teacher_name',coalesce((select display_name from public.school_staff_directory where school_id=p_school_id and user_id=pick.teacher),'Teacher'),
    'room',pick.room,'branch_id',p_branch_id,'begins_at',pick.begins_at,'ends_at',pick.ends_at,'weekday',pick.weekday));
   scheduled:=scheduled+1;
  end loop;
 end loop;
 return jsonb_build_object('version',v,'time_zone',zone,'already',carried,'scheduled',scheduled,'slots',slotlist,'missing',missing);
end $$;
commit;
