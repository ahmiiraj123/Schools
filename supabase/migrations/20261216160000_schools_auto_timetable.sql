begin;
alter table public.school_classes add constraint school_classes_school_branch_class_unique unique(school_id,branch_id,id);
alter table public.school_lessons add column branch_id uuid;
update public.school_lessons l set branch_id=c.branch_id from public.school_classes c where c.school_id=l.school_id and c.id=l.class_id;
alter table public.school_lessons alter column branch_id set not null;
alter table public.school_lessons
 drop constraint school_lessons_school_id_class_id_fkey,
 add constraint school_lessons_school_branch_class_fkey foreign key(school_id,branch_id,class_id) references public.school_classes(school_id,branch_id,id) on update cascade,
 drop constraint school_lessons_school_id_room_tstzrange_excl,
 add constraint school_lessons_branch_room_time_excl exclude using gist (school_id with =,branch_id with =,room with =,tstzrange(begins_at,ends_at,'[)') with &&);

create function schools_private.timetable_teacher_available(p_school_id uuid,p_teacher_id uuid)
returns boolean language sql stable security definer set search_path to '' as $$
 select schools_private.academic_lead(p_school_id)
  and exists(select 1 from public.school_memberships m where m.school_id=p_school_id and m.user_id=p_teacher_id and m.role='teacher' and m.active)
$$;
revoke all on function schools_private.timetable_teacher_available(uuid,uuid) from public,anon;
grant execute on function schools_private.timetable_teacher_available(uuid,uuid) to authenticated;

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
 -- No persisted links if the period later fails any integrity or overlap check.
 insert into public.school_class_subjects(school_id,class_id,subject_id) values(new.school_id,new.class_id,new.subject_id) on conflict do nothing;
 insert into schools_private.teacher_classes(school_id,class_id,teacher_user_id) values(new.school_id,new.class_id,new.teacher_user_id) on conflict do nothing;
 insert into public.school_teacher_subjects(school_id,class_id,teacher_user_id,subject_id)
 values(new.school_id,new.class_id,new.teacher_user_id,new.subject_id) on conflict do nothing;
 return new;
end $$;

CREATE OR REPLACE FUNCTION public.schools_draft_timetable(p_school_id uuid, p_class_id uuid, p_subject_id uuid, p_teacher_id uuid, p_room text, p_from date, p_to date, p_weekdays integer[], p_day_start time without time zone, p_day_end time without time zone, p_minutes integer, p_count integer)
 RETURNS TABLE(begins_at timestamp with time zone, ends_at timestamp with time zone)
 LANGUAGE plpgsql
 STABLE
 SET search_path TO ''
AS $function$
declare v_branch uuid; v_zone text;
begin
 if not schools_private.academic_lead(p_school_id) then raise exception 'Permission denied' using errcode='42501'; end if;
 if p_from is null or p_to is null or p_to<p_from or p_to-p_from>62 or p_room is null or length(trim(p_room)) not between 1 and 80 or
 p_weekdays is null or cardinality(p_weekdays) not between 1 and 7 or exists(select 1 from unnest(p_weekdays) d where d is null or d not between 1 and 7)
 or p_day_start is null or p_day_end is null or p_day_end<=p_day_start or p_minutes not between 15 and 180 or p_minutes is null or p_count is null or p_count not between 1 and 40
 or extract(epoch from p_day_end-p_day_start)<p_minutes*60
 then raise exception 'Invalid planning range' using errcode='22023'; end if;
 select branch_id into v_branch from public.school_classes where school_id=p_school_id and id=p_class_id;
 if v_branch is null or not schools_private.timetable_teacher_available(p_school_id,p_teacher_id)
 or not exists(select from public.school_subjects s where s.school_id=p_school_id and s.id=p_subject_id)
 then raise exception 'Select a class, subject and active teacher in this school' using errcode='22023'; end if;
 select timezone into v_zone from public.school_settings where school_id=p_school_id;
 if v_zone is null or not exists(select from pg_timezone_names where name=v_zone) then v_zone:='UTC'; end if;
 return query
 select chosen.start_at,chosen.start_at+make_interval(mins=>p_minutes)
 from generate_series(0,p_to-p_from) as dates(day_offset)
 cross join lateral (
  select candidate.start_at
  from generate_series(((p_from+dates.day_offset)+p_day_start) at time zone v_zone,
   (((p_from+dates.day_offset)+p_day_end) at time zone v_zone)-make_interval(mins=>p_minutes),interval '15 minutes') candidate(start_at)
  where not exists(select from public.school_lessons l where l.school_id=p_school_id
   and (l.class_id=p_class_id or l.teacher_user_id=p_teacher_id or (l.branch_id=v_branch and l.room=lower(trim(p_room))))
   and tstzrange(l.begins_at,l.ends_at,'[)') && tstzrange(candidate.start_at,candidate.start_at+make_interval(mins=>p_minutes),'[)'))
  order by candidate.start_at limit 1
 ) chosen
 where extract(isodow from (p_from+dates.day_offset))::integer=any(p_weekdays)
 order by chosen.start_at limit p_count;
end $function$
;
CREATE OR REPLACE FUNCTION public.schools_save_timetable_batch(p_school_id uuid, p_class_id uuid, p_subject_id uuid, p_teacher_id uuid, p_room text, p_minutes integer, p_starts timestamp with time zone[])
 RETURNS integer
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare saved integer;
begin
 if not schools_private.academic_lead(p_school_id) then raise exception 'Permission denied' using errcode='42501'; end if;
 if p_starts is null or cardinality(p_starts) not between 1 and 40 or p_minutes is null or p_minutes not between 15 and 180
 or p_room is null or length(trim(p_room)) not between 1 and 80
 or exists(select from unnest(p_starts) s where s is null or not isfinite(s))
 then raise exception 'Invalid confirmed draft' using errcode='22023'; end if;
 if not schools_private.timetable_teacher_available(p_school_id,p_teacher_id) then raise exception 'Teacher is not active in this school' using errcode='22023'; end if;
 insert into public.school_lessons(school_id,class_id,subject_id,teacher_user_id,begins_at,ends_at,room)
 select p_school_id,p_class_id,p_subject_id,p_teacher_id,s,s+make_interval(mins=>p_minutes),lower(trim(p_room))
 from unnest(p_starts) s order by s;
 get diagnostics saved=row_count;
 return saved;
end $function$
;
create table public.school_timetable_plans(
 school_id uuid not null, branch_id uuid not null, config jsonb not null, version integer not null default 1,
 primary key(school_id,branch_id),
 foreign key(school_id,branch_id) references public.school_branches(school_id,id) on delete cascade
);
alter table public.school_timetable_plans enable row level security;
revoke all on public.school_timetable_plans from public,anon,authenticated;

create function schools_private.planning_zone(p_school uuid)
returns text language sql stable set search_path to '' as $$
 select coalesce((select n.name from public.school_settings s join pg_timezone_names n on n.name=s.timezone where s.school_id=p_school),'UTC')
$$;
create function schools_private.planner_allowed(uuid)
returns boolean language sql stable set search_path to '' as $$
 select schools_private.has_role($1,array['owner','principal','vice_principal','administrator']::public.school_role[])
$$;
create function schools_private.period_hits_break(cfg jsonb, a timestamptz, b timestamptz, zone text)
returns boolean language sql stable set search_path to '' as $$
 select coalesce(exists(
  select 1 from generate_series(0,1) k
  cross join lateral (select ((a at time zone zone)::date+k) as d) dd
  where extract(isodow from d)::int in(select value::int from jsonb_array_elements_text(cfg->'days'))
    and a<((d+(cfg->>'break_end')::time) at time zone zone)
    and b>((d+(cfg->>'break_start')::time) at time zone zone)
 ),false)
$$;

create function schools_private.guard_timetable_break()
returns trigger language plpgsql security definer set search_path to '' as $$
declare cfg jsonb;
begin
 perform pg_advisory_xact_lock(hashtextextended(new.school_id::text,8141));
 select p.config into cfg from public.school_timetable_plans p
 join public.school_classes c on c.school_id=p.school_id and c.branch_id=p.branch_id
 where c.school_id=new.school_id and c.id=new.class_id;
 if cfg is not null and schools_private.period_hits_break(cfg,new.begins_at,new.ends_at,schools_private.planning_zone(new.school_id)) then
  raise exception 'This period overlaps the configured branch break' using errcode='P0003';
 end if;
 return new;
end $$;
revoke all on function schools_private.guard_timetable_break() from public,anon,authenticated;
create trigger aa_school_lessons_guard_break before insert or update of class_id,branch_id,begins_at,ends_at on public.school_lessons
 for each row execute function schools_private.guard_timetable_break();
drop trigger school_lessons_active_teacher on public.school_lessons;
create trigger school_lessons_active_teacher before insert or update of school_id,class_id,subject_id,teacher_user_id,begins_at,ends_at,room on public.school_lessons
 for each row execute function schools_private.guard_lesson_teacher();

create function schools_private.load_timetable_plan(p_school_id uuid,p_branch_id uuid)
returns jsonb language plpgsql stable security definer set search_path to '' as $$
declare cfg jsonb; v integer;
begin
 if not schools_private.planner_allowed(p_school_id) or not exists(select from public.school_branches where school_id=p_school_id and id=p_branch_id) then
  raise exception 'Branch timetable unavailable' using errcode='42501';
 end if;
 select config,version into cfg,v from public.school_timetable_plans where school_id=p_school_id and branch_id=p_branch_id;
 return jsonb_build_object('config',cfg,'version',coalesce(v,0),'time_zone',schools_private.planning_zone(p_school_id));
end $$;
create function schools_private.save_timetable_plan(p_school_id uuid,p_branch_id uuid,p_version integer,p_config jsonb)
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
  group by r.class_id,r.subject_id,r.teacher_user_id having count(*)>1)
 then raise exception 'Invalid, duplicate or out-of-branch teacher or subject entries' using errcode='22023'; end if;
 zone:=schools_private.planning_zone(p_school_id);
 if b1 is not null and (curr is null or (curr->'days',curr->>'break_start',curr->>'break_end') is distinct from (p_config->'days',p_config->>'break_start',p_config->>'break_end'))
 and exists(select from public.school_lessons l where l.school_id=p_school_id and l.branch_id=p_branch_id and l.ends_at>statement_timestamp()
   and schools_private.period_hits_break(p_config,l.begins_at,l.ends_at,zone))
 then raise exception 'Break overlaps a future period already scheduled in this branch' using errcode='P0003'; end if;
 insert into public.school_timetable_plans(school_id,branch_id,config,version) values(p_school_id,p_branch_id,p_config,coalesce(v,0)+1)
 on conflict(school_id,branch_id) do update set config=excluded.config,version=excluded.version;
 return coalesce(v,0)+1;
end $$;

create function schools_private.preview_auto_timetable(p_school_id uuid,p_branch_id uuid,p_week date)
returns jsonb language plpgsql stable security definer set search_path to '' as $$
declare cfg jsonb; v integer; zone text; mins integer; d1 time;d2 time;b1 time;b2 time;
 req record; pick record; slotlist jsonb:='[]'; missing jsonb:='[]'; windows jsonb; existing jsonb; already int; needed int; k int; scheduled int:=0; carried int:=0;
begin
 if not schools_private.planner_allowed(p_school_id) or not exists(select from public.school_branches where school_id=p_school_id and id=p_branch_id) then
  raise exception 'Branch timetable unavailable' using errcode='42501';
 end if;
 zone:=schools_private.planning_zone(p_school_id);
 if p_week is null or not isfinite(p_week) or extract(isodow from p_week)<>1
   or p_week<date_trunc('week',statement_timestamp() at time zone zone)::date
   or p_week>(statement_timestamp() at time zone zone)::date+180 then
  raise exception 'Choose a Monday within the next 180 days' using errcode='22023';
 end if;
 select config,version into cfg,v from public.school_timetable_plans where school_id=p_school_id and branch_id=p_branch_id;
 if cfg is null then raise exception 'Save this branch’s timetable settings first' using errcode='22023'; end if;
 mins:=(cfg->>'minutes')::int; d1:=(cfg->>'start')::time;d2:=(cfg->>'end')::time;b1:=(cfg->>'break_start')::time;b2:=(cfg->>'break_end')::time;
 select coalesce(jsonb_agg(jsonb_build_object('begins_at',s.at,'ends_at',s.at+make_interval(mins=>mins),'weekday',i+1) order by s.at),'[]') into windows
 from generate_series(0,6) i
 cross join lateral(values(d1,coalesce(b1,d2)),(b2,d2)) as w(a,b)
 cross join lateral generate_series((((p_week+i)+w.a) at time zone zone),(((p_week+i)+w.b) at time zone zone)-make_interval(mins=>mins),make_interval(mins=>mins)) s(at)
 where (i+1) in(select value::int from jsonb_array_elements_text(cfg->'days')) and s.at>=statement_timestamp();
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
    where b.class_id=req.class_id and b.subject_id=req.subject_id and b.begins_at>=(p_week::timestamp at time zone zone);
  carried:=carried+already; needed:=req.periods-already;
  if needed<=0 then continue; end if;
  if req.class_name is null or not exists(select from public.school_class_subjects where school_id=p_school_id and class_id=req.class_id and subject_id=req.subject_id) then
   missing:=missing||jsonb_build_array(jsonb_build_object('class_id',req.class_id,'class_name',req.class_name,'subject_name',req.subject_name,'count',needed,'reason','Class subject is no longer assigned'));
   continue;
  end if;
  if nullif(req.room,'') is null or coalesce(cardinality(req.teachers),0)=0 then
   missing:=missing||jsonb_build_array(jsonb_build_object('class_id',req.class_id,'class_name',req.class_name,'subject_name',req.subject_name,'count',needed,
    'reason',case when nullif(req.room,'') is null then 'No class room configured' else 'No eligible active teacher' end));
   continue;
  end if;
  for k in 1..needed loop
   with busy as materialized (
    select * from jsonb_to_recordset(existing||slotlist)
      as row(class_id uuid,subject_id uuid,teacher_user_id uuid,room text,branch_id uuid,begins_at timestamptz,ends_at timestamptz,weekday int)
   )
   select w.begins_at,w.ends_at,w.weekday,u.teacher into pick
   from jsonb_to_recordset(windows) w(begins_at timestamptz,ends_at timestamptz,weekday int)
   cross join unnest(req.teachers) u(teacher)
   where not exists(
    select from busy
    where (busy.class_id=req.class_id or busy.teacher_user_id=u.teacher or (busy.branch_id=p_branch_id and busy.room=req.room))
      and busy.begins_at<w.ends_at and w.begins_at<busy.ends_at
   )
   order by (select count(*) from busy b
    where b.class_id=req.class_id and b.subject_id=req.subject_id and b.weekday=w.weekday),
    w.begins_at,u.teacher limit 1;
   if not found then
    missing:=missing||jsonb_build_array(jsonb_build_object('class_id',req.class_id,'class_name',req.class_name,'subject_name',req.subject_name,'count',needed-k+1,'reason','No conflict-free time remains'));exit;
   end if;
   slotlist:=slotlist||jsonb_build_array(jsonb_build_object('class_id',req.class_id,'subject_id',req.subject_id,
    'teacher_user_id',pick.teacher,'class_name',req.class_name,'subject_name',req.subject_name,
    'teacher_name',coalesce((select display_name from public.school_staff_directory where school_id=p_school_id and user_id=pick.teacher),'Teacher'),
    'room',req.room,'branch_id',p_branch_id,'begins_at',pick.begins_at,'ends_at',pick.ends_at,'weekday',pick.weekday));
   scheduled:=scheduled+1;
  end loop;
 end loop;
 return jsonb_build_object('version',v,'time_zone',zone,'already',carried,'scheduled',scheduled,'slots',slotlist,'missing',missing);
end $$;

create function schools_private.publish_auto_timetable(p_school_id uuid,p_branch_id uuid,p_week date,p_reviewed jsonb)
returns integer language plpgsql security definer set search_path to '' as $$
declare current_plan jsonb; added int;
begin
 if not schools_private.planner_allowed(p_school_id) then raise exception 'Timetable publishing is restricted' using errcode='42501'; end if;
 if p_reviewed is null or pg_column_size(p_reviewed)>500000 then raise exception 'Invalid draft' using errcode='22023'; end if;
 perform pg_advisory_xact_lock(hashtextextended(p_school_id::text,8141));
 current_plan:=schools_private.preview_auto_timetable(p_school_id,p_branch_id,p_week);
 if p_reviewed is distinct from current_plan then raise exception 'The timetable changed. Generate a fresh draft.' using errcode='40001'; end if;
 if jsonb_array_length(current_plan->'slots')=0 then raise exception 'There are no periods to publish' using errcode='22023'; end if;
 insert into public.school_lessons(school_id,class_id,subject_id,teacher_user_id,begins_at,ends_at,room)
 select p_school_id,p.class_id,p.subject_id,p.teacher_user_id,p.begins_at,p.ends_at,p.room
 from jsonb_to_recordset(current_plan->'slots') p(class_id uuid,subject_id uuid,teacher_user_id uuid,begins_at timestamptz,ends_at timestamptz,room text)
 order by p.begins_at,p.class_id;
 get diagnostics added=row_count;
 return added;
end $$;

revoke all on function schools_private.load_timetable_plan(uuid,uuid) from public,anon;
grant execute on function schools_private.load_timetable_plan(uuid,uuid) to authenticated;
create function public.schools_load_timetable_plan(p_school_id uuid,p_branch_id uuid) returns jsonb language sql security invoker set search_path to '' as $$
 select schools_private.load_timetable_plan(p_school_id,p_branch_id)
$$;
revoke all on function public.schools_load_timetable_plan(uuid,uuid) from public,anon;
grant execute on function public.schools_load_timetable_plan(uuid,uuid) to authenticated;

revoke all on function schools_private.save_timetable_plan(uuid,uuid,integer,jsonb) from public,anon;
grant execute on function schools_private.save_timetable_plan(uuid,uuid,integer,jsonb) to authenticated;
create function public.schools_save_timetable_plan(p_school_id uuid,p_branch_id uuid,p_version integer,p_config jsonb) returns integer language sql security invoker set search_path to '' as $$
 select schools_private.save_timetable_plan(p_school_id,p_branch_id,p_version,p_config)
$$;
revoke all on function public.schools_save_timetable_plan(uuid,uuid,integer,jsonb) from public,anon;
grant execute on function public.schools_save_timetable_plan(uuid,uuid,integer,jsonb) to authenticated;

revoke all on function schools_private.preview_auto_timetable(uuid,uuid,date) from public,anon;
grant execute on function schools_private.preview_auto_timetable(uuid,uuid,date) to authenticated;
create function public.schools_preview_auto_timetable(p_school_id uuid,p_branch_id uuid,p_week date) returns jsonb language sql security invoker set search_path to '' as $$
 select schools_private.preview_auto_timetable(p_school_id,p_branch_id,p_week)
$$;
revoke all on function public.schools_preview_auto_timetable(uuid,uuid,date) from public,anon;
grant execute on function public.schools_preview_auto_timetable(uuid,uuid,date) to authenticated;

revoke all on function schools_private.publish_auto_timetable(uuid,uuid,date,jsonb) from public,anon;
grant execute on function schools_private.publish_auto_timetable(uuid,uuid,date,jsonb) to authenticated;
create function public.schools_publish_auto_timetable(p_school_id uuid,p_branch_id uuid,p_week date,p_reviewed jsonb) returns integer language sql security invoker set search_path to '' as $$
 select schools_private.publish_auto_timetable(p_school_id,p_branch_id,p_week,p_reviewed)
$$;
revoke all on function public.schools_publish_auto_timetable(uuid,uuid,date,jsonb) from public,anon;
grant execute on function public.schools_publish_auto_timetable(uuid,uuid,date,jsonb) to authenticated;

create function schools_private.timetable_break_conflict(p_school uuid,p_branch uuid,a timestamptz,b timestamptz)
returns boolean language sql stable security definer set search_path to '' as $planner$
 select case when schools_private.academic_lead(p_school) then coalesce(
  (select schools_private.period_hits_break(config,a,b,schools_private.planning_zone(p_school)) from public.school_timetable_plans where school_id=p_school and branch_id=p_branch),false)
 else true end
$planner$;
revoke all on function schools_private.timetable_break_conflict(uuid,uuid,timestamptz,timestamptz) from public,anon;
grant execute on function schools_private.timetable_break_conflict(uuid,uuid,timestamptz,timestamptz) to authenticated;
CREATE OR REPLACE FUNCTION public.schools_draft_timetable(p_school_id uuid, p_class_id uuid, p_subject_id uuid, p_teacher_id uuid, p_room text, p_from date, p_to date, p_weekdays integer[], p_day_start time without time zone, p_day_end time without time zone, p_minutes integer, p_count integer)
 RETURNS TABLE(begins_at timestamp with time zone, ends_at timestamp with time zone)
 LANGUAGE plpgsql
 STABLE
 SET search_path TO ''
AS $function$
declare v_branch uuid; v_zone text;
begin
 if not schools_private.academic_lead(p_school_id) then raise exception 'Permission denied' using errcode='42501'; end if;
 if p_from is null or p_to is null or p_to<p_from or p_to-p_from>62 or p_room is null or length(trim(p_room)) not between 1 and 80 or
 p_weekdays is null or cardinality(p_weekdays) not between 1 and 7 or exists(select 1 from unnest(p_weekdays) d where d is null or d not between 1 and 7)
 or p_day_start is null or p_day_end is null or p_day_end<=p_day_start or p_minutes not between 15 and 180 or p_minutes is null or p_count is null or p_count not between 1 and 40
 or extract(epoch from p_day_end-p_day_start)<p_minutes*60
 then raise exception 'Invalid planning range' using errcode='22023'; end if;
 select branch_id into v_branch from public.school_classes where school_id=p_school_id and id=p_class_id;
 if v_branch is null or not schools_private.timetable_teacher_available(p_school_id,p_teacher_id)
 or not exists(select from public.school_subjects s where s.school_id=p_school_id and s.id=p_subject_id)
 then raise exception 'Select a class, subject and active teacher in this school' using errcode='22023'; end if;
 select timezone into v_zone from public.school_settings where school_id=p_school_id;
 if v_zone is null or not exists(select from pg_timezone_names where name=v_zone) then v_zone:='UTC'; end if;
 return query
 select chosen.start_at,chosen.start_at+make_interval(mins=>p_minutes)
 from generate_series(0,p_to-p_from) as dates(day_offset)
 cross join lateral (
  select candidate.start_at
  from generate_series(((p_from+dates.day_offset)+p_day_start) at time zone v_zone,
   (((p_from+dates.day_offset)+p_day_end) at time zone v_zone)-make_interval(mins=>p_minutes),interval '15 minutes') candidate(start_at)
  where not schools_private.timetable_break_conflict(p_school_id,v_branch,candidate.start_at,candidate.start_at+make_interval(mins=>p_minutes))
   and not exists(select from public.school_lessons l where l.school_id=p_school_id
   and (l.class_id=p_class_id or l.teacher_user_id=p_teacher_id or (l.branch_id=v_branch and l.room=lower(trim(p_room))))
   and tstzrange(l.begins_at,l.ends_at,'[)') && tstzrange(candidate.start_at,candidate.start_at+make_interval(mins=>p_minutes),'[)'))
  order by candidate.start_at limit 1
 ) chosen
 where extract(isodow from (p_from+dates.day_offset))::integer=any(p_weekdays)
 order by chosen.start_at limit p_count;
end $function$
;
commit;
