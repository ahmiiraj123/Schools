begin;
create table public.school_timetable_rooms(
 school_id uuid not null,branch_id uuid not null,room_key text not null,label text not null,available boolean not null default true,
 primary key(school_id,branch_id,room_key),
 foreign key(school_id,branch_id) references public.school_branches(school_id,id) on delete cascade,
 check(length(room_key) between 1 and 80 and room_key=lower(btrim(room_key))),check(length(label) between 1 and 80)
);
alter table public.school_timetable_rooms enable row level security;
revoke all on public.school_timetable_rooms from public,anon,authenticated;
grant select on public.school_timetable_rooms to authenticated;
create policy timetable_rooms_read on public.school_timetable_rooms for select to authenticated
 using (schools_private.planner_allowed(school_id));

create function schools_private.save_timetable_room(p_school_id uuid,p_branch_id uuid,p_label text,p_available boolean)
returns boolean language plpgsql security definer set search_path to '' as $$
declare label text:=btrim(p_label);
begin
 if not schools_private.planner_allowed(p_school_id) or not exists(select from public.school_branches where school_id=p_school_id and id=p_branch_id) then
  raise exception 'Branch room settings unavailable' using errcode='42501'; end if;
 if label is null or length(label) not between 1 and 80 or p_available is null then raise exception 'Invalid room name or status' using errcode='22023';end if;
 perform pg_advisory_xact_lock(hashtextextended(p_school_id::text,8141));
 insert into public.school_timetable_rooms(school_id,branch_id,room_key,label,available) values(p_school_id,p_branch_id,lower(label),label,p_available)
 on conflict(school_id,branch_id,room_key) do update set label=excluded.label,available=excluded.available;
 return true;
end $$;
revoke all on function schools_private.save_timetable_room(uuid,uuid,text,boolean) from public,anon;
grant execute on function schools_private.save_timetable_room(uuid,uuid,text,boolean) to authenticated;
create function public.schools_save_timetable_room(p_school_id uuid,p_branch_id uuid,p_label text,p_available boolean)
returns boolean language sql security invoker set search_path to '' as $$ select schools_private.save_timetable_room(p_school_id,p_branch_id,p_label,p_available) $$;
revoke all on function public.schools_save_timetable_room(uuid,uuid,text,boolean) from public,anon;
grant execute on function public.schools_save_timetable_room(uuid,uuid,text,boolean) to authenticated;

create function schools_private.guard_configured_timetable_room()
returns trigger language plpgsql security definer set search_path to '' as $$
declare branch uuid;
begin
 perform pg_advisory_xact_lock(hashtextextended(new.school_id::text,8141));
 select branch_id into branch from public.school_classes where school_id=new.school_id and id=new.class_id;
 if exists(select 1 from public.school_timetable_rooms where school_id=new.school_id and branch_id=branch)
  and not exists(select 1 from public.school_timetable_rooms where school_id=new.school_id and branch_id=branch and room_key=lower(btrim(new.room)) and available) then
  raise exception 'Choose an available room in this branch' using errcode='P0005'; end if;
 return new;
end $$;
revoke all on function schools_private.guard_configured_timetable_room() from public,anon,authenticated;
create trigger ab_school_lessons_guard_room before insert or update of class_id,branch_id,room,begins_at,ends_at on public.school_lessons
 for each row execute function schools_private.guard_configured_timetable_room();

create or replace function schools_private.save_timetable_plan(p_school_id uuid,p_branch_id uuid,p_version integer,p_config jsonb)
returns integer language plpgsql security definer set search_path to '' as $$
declare v integer; d1 time; d2 time; b1 time; b2 time; mins integer; zone text; curr jsonb;
begin
 if not schools_private.planner_allowed(p_school_id) or not exists(select from public.school_branches where school_id=p_school_id and id=p_branch_id) then
  raise exception 'Branch timetable unavailable' using errcode='42501';
 end if;
 perform pg_advisory_xact_lock(hashtextextended(p_school_id::text,8141));
 select version,config into v,curr from public.school_timetable_plans where school_id=p_school_id and branch_id=p_branch_id;
 if coalesce(v,0) is distinct from p_version then raise exception 'Settings changed. Reload before saving.' using errcode='40001'; end if;
 if p_config is null or jsonb_typeof(p_config) is distinct from 'object'
 or jsonb_typeof(p_config->'days') is distinct from 'array' or jsonb_typeof(p_config->'requirements') is distinct from 'array'
 or jsonb_typeof(p_config->'qualifications') is distinct from 'array' or pg_column_size(p_config)>500000 then
  raise exception 'Invalid settings' using errcode='22023';
 end if;
 d1:=(p_config->>'start')::time;d2:=(p_config->>'end')::time;mins:=(p_config->>'minutes')::int;
 b1:=(p_config->>'break_start')::time;b2:=(p_config->>'break_end')::time;
 if d1 is null or d2 is null or mins is null or mins not between 15 and 180 or extract(epoch from d2-d1) not between mins*60 and 43200
 or (b1 is null)<>(b2 is null) or (b1 is not null and not (b1>=d1 and b2<=d2 and b1<b2))
 or jsonb_array_length(p_config->'days') not between 1 and 7
 or exists(select from jsonb_array_elements_text(p_config->'days') v(day) where day is null or day::int not between 1 and 7)
 or exists(select from jsonb_array_elements_text(p_config->'days') v(day) group by day having count(*)>1)
 then raise exception 'Invalid hours, teaching days, or break' using errcode='22023'; end if;
 if jsonb_array_length(p_config->'requirements')>300 or jsonb_array_length(p_config->'qualifications')>2500
 or coalesce((select sum(periods) from jsonb_to_recordset(p_config->'requirements') as r(class_id uuid,subject_id uuid,periods int)),0)>350
 or exists(select from jsonb_to_recordset(p_config->'requirements') as r(class_id uuid,subject_id uuid,periods int)
  where r.periods is null or r.periods not between 1 and 15 or not exists(
   select from public.school_class_subjects a join public.school_classes c on c.school_id=a.school_id and c.id=a.class_id
   where a.school_id=p_school_id and c.branch_id=p_branch_id and a.class_id=r.class_id and a.subject_id=r.subject_id))
 or exists(select from jsonb_to_recordset(p_config->'requirements') as r(class_id uuid,subject_id uuid,periods int)
  group by r.class_id,r.subject_id having count(*)>1)
 or exists(select from jsonb_to_recordset(p_config->'qualifications') as r(class_id uuid,subject_id uuid,teacher_user_id uuid)
  where not exists(select from public.school_class_subjects a join public.school_classes c on c.school_id=a.school_id and c.id=a.class_id
    where a.school_id=p_school_id and c.branch_id=p_branch_id and a.class_id=r.class_id and a.subject_id=r.subject_id)
    or not exists(select from public.school_memberships m where m.school_id=p_school_id and m.user_id=r.teacher_user_id and m.role='teacher' and m.active))
 or exists(select from jsonb_to_recordset(p_config->'qualifications') as r(class_id uuid,subject_id uuid,teacher_user_id uuid)
  group by r.class_id,r.subject_id having count(*)>1)
 then raise exception 'Use only one active teacher per class and subject, and choose records from this branch' using errcode='22023'; end if;
 zone:=schools_private.planning_zone(p_school_id);
 if b1 is not null and (curr is null or (curr->'days',curr->>'break_start',curr->>'break_end') is distinct from (p_config->'days',p_config->>'break_start',p_config->>'break_end'))
 and exists(select from public.school_lessons l where l.school_id=p_school_id and l.branch_id=p_branch_id and l.ends_at>statement_timestamp()
   and schools_private.period_hits_break(p_config,l.begins_at,l.ends_at,zone))
 then raise exception 'Break overlaps a future period already scheduled in this branch' using errcode='P0003'; end if;
 insert into public.school_timetable_plans(school_id,branch_id,config,version) values(p_school_id,p_branch_id,p_config,coalesce(v,0)+1)
 on conflict(school_id,branch_id) do update set config=excluded.config,version=excluded.version;
 return coalesce(v,0)+1;
end $$;


create function schools_private.preview_timetable_window(p_school_id uuid,p_branch_id uuid,p_week date,p_from date,p_until date)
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
 select config,version into cfg,v from public.school_timetable_plans where school_id=p_school_id and branch_id=p_branch_id;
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


revoke all on function schools_private.preview_timetable_window(uuid,uuid,date,date,date) from public,anon,authenticated;
create or replace function schools_private.preview_auto_timetable(p_school_id uuid,p_branch_id uuid,p_week date)
returns jsonb language sql stable security definer set search_path to '' as $$
 select schools_private.preview_timetable_window(p_school_id,p_branch_id,p_week,p_week,p_week+7)
$$;

create table public.school_rolling_timetables(
 school_id uuid not null, branch_id uuid not null,
 pattern jsonb not null, next_month date not null, active boolean not null default true,
 actor_id uuid not null, last_month date, last_added int not null default 0,last_skipped int not null default 0, last_note text, checked_at timestamptz,
 primary key(school_id,branch_id),foreign key(school_id,branch_id) references public.school_branches(school_id,id) on delete cascade
);
alter table public.school_rolling_timetables enable row level security;
revoke all on public.school_rolling_timetables from public,anon,authenticated;

create function schools_private.repeat_timetable_month(p_school uuid,p_branch uuid,p_month date,p_pattern jsonb)
returns jsonb language sql stable security definer set search_path to '' as $$
 with context as (
  select schools_private.planning_zone(p_school) as zone,p.config
  from public.school_timetable_plans p where p.school_id=p_school and p.branch_id=p_branch
 ), proposed as (
  select d.day,p.*,((d.day+p.starts) at time zone c.zone) as begins_at,((d.day+p.ends) at time zone c.zone) as ends_at,c.zone,c.config
  from context c cross join lateral (
   select p_month+i as day from generate_series(0,((p_month+interval '1 month')::date-p_month)-1) i
  ) d join jsonb_to_recordset(p_pattern) p(class_id uuid,subject_id uuid,teacher_user_id uuid,room text,weekday int,starts time,ends time)
   on p.weekday=extract(isodow from d.day)::int
 ), evaluated as (
  select q.*,coalesce(c.name,'Class removed') as class_name,coalesce(s.name,'Subject removed') as subject_name,
   coalesce(sd.display_name,'Teacher') as teacher_name,
   case
    when exists(select from public.school_lessons l where l.school_id=p_school and l.class_id=q.class_id and l.subject_id=q.subject_id and l.teacher_user_id=q.teacher_user_id and l.room=q.room and l.begins_at=q.begins_at and l.ends_at=q.ends_at) then 'already'
    when c.id is null or not exists(select from public.school_class_subjects cs where cs.school_id=p_school and cs.class_id=q.class_id and cs.subject_id=q.subject_id) then 'Class or subject no longer available'
    when not exists(select from public.school_memberships m where m.school_id=p_school and m.role='teacher' and m.active and m.user_id=q.teacher_user_id)
      or not exists(select from jsonb_to_recordset(q.config->'qualifications') z(class_id uuid,subject_id uuid,teacher_user_id uuid)
       where (z.class_id,z.subject_id,z.teacher_user_id)=(q.class_id,q.subject_id,q.teacher_user_id))
      then 'Teacher is no longer eligible'
    when not exists(select from public.school_timetable_rooms r where r.school_id=p_school and r.branch_id=p_branch and r.room_key=q.room and r.available) then 'Room unavailable'
    when not exists(select from jsonb_array_elements_text(q.config->'days') w(d) where w.d::int=q.weekday)
      or q.starts<(q.config->>'start')::time or q.ends>(q.config->>'end')::time
      or q.ends_at<=q.begins_at or q.ends_at-q.begins_at>interval '12 hours'
      or schools_private.period_hits_break(q.config,q.begins_at,q.ends_at,q.zone)
      then 'Outside current hours or overlaps a break'
    when exists(select from public.school_lessons l where l.school_id=p_school
       and (l.class_id=q.class_id or l.teacher_user_id=q.teacher_user_id or (l.branch_id=p_branch and l.room=q.room))
       and l.begins_at<q.ends_at and q.begins_at<l.ends_at) then 'Class, teacher or room conflict'
    else 'ready'
   end result
  from proposed q
  left join public.school_classes c on c.school_id=p_school and c.branch_id=p_branch and c.id=q.class_id
  left join public.school_subjects s on s.school_id=p_school and s.id=q.subject_id
  left join public.school_staff_directory sd on sd.school_id=p_school and sd.user_id=q.teacher_user_id
  where q.begins_at>=statement_timestamp()
 ), summaries as (
  select class_name,subject_name,result as reason,count(*) as count
  from evaluated where result not in ('ready','already') group by 1,2,3
 )
 select jsonb_build_object(
  'slots',coalesce((select jsonb_agg(jsonb_build_object('class_id',class_id,'subject_id',subject_id,'teacher_user_id',teacher_user_id,
    'class_name',class_name,'subject_name',subject_name,'teacher_name',teacher_name,'room',room,'begins_at',begins_at,'ends_at',ends_at)
    order by begins_at,class_id,subject_id) from evaluated where result='ready'),'[]'),
  'missing',coalesce((select jsonb_agg(to_jsonb(s) order by class_name,subject_name,reason) from summaries s),'[]'),
  'already',(select count(*) from evaluated where result='already')
 )
$$;
revoke all on function schools_private.repeat_timetable_month(uuid,uuid,date,jsonb) from public,anon,authenticated;

create function schools_private.preview_timetable_period(p_school_id uuid,p_branch_id uuid,p_mode text,p_start date)
returns jsonb language plpgsql stable security definer set search_path to '' as $$
declare zone text; d date; first_monday date; next_month date; work jsonb; tpl jsonb; allslots jsonb:='[]'; missing jsonb:='[]'; carried int:=0; config jsonb; rev int; t date;
begin
 if not schools_private.planner_allowed(p_school_id) or not exists(select from public.school_branches where school_id=p_school_id and id=p_branch_id) then raise exception 'Branch timetable unavailable' using errcode='42501';end if;
 if p_mode='weekly' then return schools_private.preview_auto_timetable(p_school_id,p_branch_id,p_start);end if;
 zone:=schools_private.planning_zone(p_school_id);t:=(statement_timestamp() at time zone zone)::date;
 if p_mode is null or p_mode not in ('monthly','rolling') or p_start is null or extract(day from p_start)<>1 or p_start<date_trunc('month',t)::date or p_start>t+145 then
  raise exception 'Choose a month within the next five months' using errcode='22023';end if;
 select p.config,p.version into config,rev from public.school_timetable_plans p where school_id=p_school_id and branch_id=p_branch_id;
 if config is null then raise exception 'Save the branch settings first' using errcode='22023';end if;
 next_month:=(p_start+interval '1 month')::date;
 first_monday:=greatest(date_trunc('week',p_start)::date,date_trunc('week',t)::date);
 if p_mode='monthly' then
  d:=first_monday;
  while d<next_month loop
   work:=schools_private.preview_timetable_window(p_school_id,p_branch_id,d,greatest(p_start,d),least(next_month,d+7));
   allslots:=allslots||(work->'slots');missing:=missing||(work->'missing');carried:=carried+coalesce((work->>'already')::int,0);
   d:=d+7;
  end loop;
  return jsonb_build_object('version',rev,'time_zone',zone,'already',carried,'slots',allslots,'missing',missing,'mode',p_mode);
 end if;

 -- A rolling month repeats one reviewed, complete weekday pattern; not a fresh allocation each month.
 d:=greatest(date_trunc('week',p_start+6)::date,case when extract(isodow from t)=1 then t else date_trunc('week',t)::date+7 end);
 if d+7>next_month then raise exception 'Choose a month with a full upcoming week for the rolling pattern' using errcode='P0006';end if;
 work:=schools_private.preview_auto_timetable(p_school_id,p_branch_id,d);
 with newslots as (
  select x.class_id,x.subject_id,x.teacher_user_id,x.room,x.begins_at,x.ends_at from jsonb_to_recordset(work->'slots')
   x(class_id uuid,subject_id uuid,teacher_user_id uuid,room text,begins_at timestamptz,ends_at timestamptz)
 ), prior as (
  select l.class_id,l.subject_id,l.teacher_user_id,l.room,l.begins_at,l.ends_at
  from public.school_lessons l join jsonb_to_recordset(config->'requirements') r(class_id uuid,subject_id uuid)
    on (r.class_id,r.subject_id)=(l.class_id,l.subject_id)
  where l.school_id=p_school_id and l.branch_id=p_branch_id and l.begins_at>=(d::timestamp at time zone zone) and l.begins_at<((d+7)::timestamp at time zone zone)
    and (l.begins_at at time zone zone)::date=(l.ends_at at time zone zone)::date
    and exists(select from jsonb_to_recordset(config->'qualifications') z(class_id uuid,subject_id uuid,teacher_user_id uuid)
         where (z.class_id,z.subject_id,z.teacher_user_id)=(l.class_id,l.subject_id,l.teacher_user_id))
    and exists(select from public.school_timetable_rooms r where r.school_id=p_school_id and r.branch_id=p_branch_id and r.room_key=l.room and r.available)
    and not schools_private.period_hits_break(config,l.begins_at,l.ends_at,zone)
 ), combined as (
  select *,row_number() over(partition by class_id,subject_id order by begins_at,teacher_user_id) rn from (select * from newslots union select * from prior) q
 ), pattern as (
  select n.class_id,n.subject_id,n.teacher_user_id,n.room,extract(isodow from n.begins_at at time zone zone)::int as weekday,
   (n.begins_at at time zone zone)::time as starts,(n.ends_at at time zone zone)::time as ends
  from combined n join jsonb_to_recordset(config->'requirements') q(class_id uuid,subject_id uuid,periods int)
  on (n.class_id,n.subject_id)=(q.class_id,q.subject_id) and n.rn<=q.periods
 )
 select coalesce(jsonb_agg(to_jsonb(p) order by weekday,starts,class_id,subject_id),'[]') into tpl from pattern p;
 if jsonb_array_length(tpl)=0 then return jsonb_build_object('version',rev,'time_zone',zone,'already',0,'slots','[]'::jsonb,'missing',work->'missing','mode',p_mode,'pattern',tpl);end if;
 work:=schools_private.repeat_timetable_month(p_school_id,p_branch_id,p_start,tpl)||jsonb_build_object('template_missing',work->'missing');
 return work||jsonb_build_object('version',rev,'time_zone',zone,'mode',p_mode,'pattern',tpl,'pattern_week',d);
end $$;
revoke all on function schools_private.preview_timetable_period(uuid,uuid,text,date) from public,anon;
grant execute on function schools_private.preview_timetable_period(uuid,uuid,text,date) to authenticated;
create function public.schools_preview_timetable_period(p_school_id uuid,p_branch_id uuid,p_mode text,p_start date) returns jsonb language sql security invoker set search_path to '' as $$
 select schools_private.preview_timetable_period(p_school_id,p_branch_id,p_mode,p_start)
$$;
revoke all on function public.schools_preview_timetable_period(uuid,uuid,text,date) from public,anon;
grant execute on function public.schools_preview_timetable_period(uuid,uuid,text,date) to authenticated;

create function schools_private.insert_period_plan(p_school uuid,p_slots jsonb) returns integer language plpgsql set search_path to '' as $$
declare n integer;
begin
 insert into public.school_lessons(school_id,class_id,subject_id,teacher_user_id,begins_at,ends_at,room)
 select p_school,p.class_id,p.subject_id,p.teacher_user_id,p.begins_at,p.ends_at,p.room
 from jsonb_to_recordset(p_slots) p(class_id uuid,subject_id uuid,teacher_user_id uuid,begins_at timestamptz,ends_at timestamptz,room text)
 order by p.begins_at,p.class_id;
 get diagnostics n=row_count;
 return n;
end $$;
revoke all on function schools_private.insert_period_plan(uuid,jsonb) from public,anon,authenticated;

create function schools_private.publish_timetable_period(p_school_id uuid,p_branch_id uuid,p_mode text,p_start date,p_reviewed jsonb) returns integer language plpgsql security definer set search_path to '' as $$
declare q jsonb; n integer;
begin
 if not schools_private.planner_allowed(p_school_id) then raise exception 'Timetable publishing restricted' using errcode='42501'; end if;
 if p_reviewed is null or pg_column_size(p_reviewed)>2000000 then raise exception 'Invalid draft' using errcode='22023';end if;
 perform pg_advisory_xact_lock(hashtextextended(p_school_id::text,8141));
 q:=schools_private.preview_timetable_period(p_school_id,p_branch_id,p_mode,p_start);
 if q is distinct from p_reviewed then raise exception 'The timetable changed. Generate a fresh draft.' using errcode='40001';end if;
 if jsonb_array_length(q->'slots')=0 then raise exception 'No new periods to publish' using errcode='22023';end if;
 if p_mode='rolling' then
  if to_regclass('cron.job') is null then raise exception 'Rolling scheduling worker is not configured' using errcode='P0006';end if;
  if exists(select from public.school_rolling_timetables where school_id=p_school_id and branch_id=p_branch_id and active) then
   raise exception 'Stop the existing rolling timetable before starting another' using errcode='P0006';end if;
 end if;
 n:=schools_private.insert_period_plan(p_school_id,q->'slots');
 if p_mode='rolling' then
  insert into public.school_rolling_timetables(school_id,branch_id,pattern,next_month,actor_id,last_month,last_added,active)
   values(p_school_id,p_branch_id,q->'pattern',(p_start+interval '1 month')::date,auth.uid(),p_start,n,true)
   on conflict(school_id,branch_id) do update set pattern=excluded.pattern,next_month=excluded.next_month,actor_id=excluded.actor_id,
   last_month=excluded.last_month,last_added=excluded.last_added,active=true,last_skipped=0,last_note=null,checked_at=null;
 end if;
 return n;
end $$;
revoke all on function schools_private.publish_timetable_period(uuid,uuid,text,date,jsonb) from public,anon;
grant execute on function schools_private.publish_timetable_period(uuid,uuid,text,date,jsonb) to authenticated;
create function public.schools_publish_timetable_period(p_school_id uuid,p_branch_id uuid,p_mode text,p_start date,p_reviewed jsonb) returns integer language sql security invoker set search_path to '' as $$
 select schools_private.publish_timetable_period(p_school_id,p_branch_id,p_mode,p_start,p_reviewed)
$$;
revoke all on function public.schools_publish_timetable_period(uuid,uuid,text,date,jsonb) from public,anon;
grant execute on function public.schools_publish_timetable_period(uuid,uuid,text,date,jsonb) to authenticated;

create function schools_private.rolling_timetable_control(p_school_id uuid,p_branch_id uuid,p_stop boolean default false)
returns jsonb language plpgsql security definer set search_path to '' as $$
declare row public.school_rolling_timetables%rowtype;
begin
 if not schools_private.planner_allowed(p_school_id) or not exists(select from public.school_branches where school_id=p_school_id and id=p_branch_id) then raise exception 'Branch timetable unavailable' using errcode='42501';end if;
 if p_stop then
  perform pg_advisory_xact_lock(hashtextextended(p_school_id::text,8141));
  update public.school_rolling_timetables set active=false,last_note='Stopped; previously published periods were kept.' where school_id=p_school_id and branch_id=p_branch_id and active;
 end if;
 select * into row from public.school_rolling_timetables where school_id=p_school_id and branch_id=p_branch_id;
 return jsonb_build_object('active',coalesce(row.active,false),'next_month',row.next_month,'last_month',row.last_month,
  'last_added',row.last_added,'last_skipped',row.last_skipped,'last_note',row.last_note,'checked_at',row.checked_at);
end $$;
revoke all on function schools_private.rolling_timetable_control(uuid,uuid,boolean) from public,anon;
grant execute on function schools_private.rolling_timetable_control(uuid,uuid,boolean) to authenticated;
create function public.schools_rolling_timetable_control(p_school_id uuid,p_branch_id uuid,p_stop boolean default false) returns jsonb language sql security invoker set search_path to '' as $$
 select schools_private.rolling_timetable_control(p_school_id,p_branch_id,p_stop)
$$;
revoke all on function public.schools_rolling_timetable_control(uuid,uuid,boolean) from public,anon;
grant execute on function public.schools_rolling_timetable_control(uuid,uuid,boolean) to authenticated;

create function schools_private.run_rolling_timetables()
returns integer language plpgsql security definer set search_path to '' as $$
declare due record; job public.school_rolling_timetables%rowtype; localday date; firstmonth date; limitmonth date; target date; q jsonb; n int; missed int; done int:=0;
begin
 for due in
  select r.school_id,r.branch_id
  from public.school_rolling_timetables r join public.schools sc on sc.id=r.school_id and sc.status='active'
  cross join lateral (select (statement_timestamp() at time zone schools_private.planning_zone(r.school_id))::date as d) l
  where r.active and r.next_month<=(date_trunc('month',l.d)::date+case when extract(day from l.d)>=24 then interval '1 month' else interval '0' end)::date
  and exists(select from public.school_memberships m where m.school_id=r.school_id and m.user_id=r.actor_id and m.active and m.role in ('owner','administrator','principal','vice_principal'))
  and (not exists(select from schools_private.membership_enforcement where enabled)
    or exists(select from public.school_plan_assignments p where p.school_id=r.school_id and p.ended_at is null and p.starts_on<=schools_private.membership_today() and p.ends_on>schools_private.membership_today()))
  order by r.checked_at asc nulls first,r.next_month limit 12
 loop
  if not pg_try_advisory_xact_lock(hashtextextended(due.school_id::text,8141)) then continue;end if;
  select * into job from public.school_rolling_timetables where school_id=due.school_id and branch_id=due.branch_id and active for update;
  if not found then continue;end if;
  localday:=(statement_timestamp() at time zone schools_private.planning_zone(job.school_id))::date;
  firstmonth:=date_trunc('month',localday)::date;
  limitmonth:=(firstmonth+case when extract(day from localday)>=24 then interval '1 month' else interval '0' end)::date;
  if job.next_month>limitmonth then continue;end if;
  target:=greatest(job.next_month,firstmonth);
  begin
   q:=schools_private.repeat_timetable_month(job.school_id,job.branch_id,target,job.pattern);
   n:=schools_private.insert_period_plan(job.school_id,q->'slots');
   select coalesce(sum((r->>'count')::int),0) into missed from jsonb_array_elements(q->'missing') r;
   update public.school_rolling_timetables set next_month=(target+interval '1 month')::date,last_month=target,last_added=n,
    last_skipped=missed,last_note=case when missed>0 then 'Some periods could not be repeated because of changed availability or a conflict.' end,checked_at=statement_timestamp()
   where school_id=job.school_id and branch_id=job.branch_id;
   done:=done+1;
  exception when others then
   update public.school_rolling_timetables set last_note='The next month could not be scheduled. The system will retry.',checked_at=statement_timestamp()
   where school_id=job.school_id and branch_id=job.branch_id;
  end;
 end loop;
 return done;
end $$;
revoke all on function schools_private.run_rolling_timetables() from public,anon,authenticated;

do $job$
begin
 if exists(select from pg_available_extensions where name='pg_cron') and current_setting('shared_preload_libraries',true) like '%pg_cron%' then
  create extension if not exists pg_cron;
  perform cron.schedule('schools-extend-rolling-timetables','17 1 * * *','select schools_private.run_rolling_timetables()');
 end if;
end $job$;
commit;
