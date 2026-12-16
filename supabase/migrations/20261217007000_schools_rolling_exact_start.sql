begin;

alter table public.school_rolling_timetables add column starts_on date;

create function schools_private.label_rolling_pattern(p_school uuid,p_branch uuid,p_pattern jsonb)
returns jsonb language sql stable set search_path to '' as $$
 select coalesce(jsonb_agg(x.item || jsonb_build_object(
  'class_name',coalesce(c.name,'Class removed'),
  'subject_name',coalesce(s.name,'Subject removed'),
  'teacher_name',coalesce(nullif(btrim(sd.display_name),''),case when u.email_confirmed_at is not null then nullif(split_part(u.email,'@',1),'') end,'Teacher'),
  'room_label',coalesce(r.label,x.item->>'room')) order by x.ord),'[]'::jsonb)
 from jsonb_array_elements(coalesce(p_pattern,'[]'::jsonb)) with ordinality x(item,ord)
 left join public.school_classes c on c.school_id=p_school and c.branch_id=p_branch and c.id=(x.item->>'class_id')::uuid
 left join public.school_subjects s on s.school_id=p_school and s.id=(x.item->>'subject_id')::uuid
 left join public.school_staff_directory sd on sd.school_id=p_school and sd.user_id=(x.item->>'teacher_user_id')::uuid
 left join auth.users u on u.id=(x.item->>'teacher_user_id')::uuid
 left join public.school_timetable_rooms r on r.school_id=p_school and r.branch_id=p_branch and r.room_key=(x.item->>'room')
$$;
revoke all on function schools_private.label_rolling_pattern(uuid,uuid,jsonb) from public,anon,authenticated;
create function schools_private.rolling_worker_ready()
returns boolean language plpgsql stable set search_path to '' as $$
declare ready boolean;
begin
 if to_regclass('cron.job') is null then return false;end if;
 execute 'select exists(select from cron.job where jobname=$1 and active)' into ready using 'schools-extend-rolling-timetables';
 return ready;
end $$;
revoke all on function schools_private.rolling_worker_ready() from public,anon,authenticated;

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
  select r.*,c.name as class_name,s.name as subject_name,a.teachers
  from jsonb_to_recordset(cfg->'requirements') r(class_id uuid,subject_id uuid,periods int)
  join public.school_class_subjects link on link.school_id=p_school_id and link.class_id=r.class_id and link.subject_id=r.subject_id
  left join public.school_classes c on c.school_id=p_school_id and c.branch_id=p_branch_id and c.id=r.class_id
  left join public.school_subjects s on s.school_id=p_school_id and s.id=r.subject_id
  left join available a on a.class_id=r.class_id and a.subject_id=r.subject_id
  order by cardinality(a.teachers) asc nulls first,r.periods desc,r.class_id,r.subject_id
 loop
  select least(req.periods,count(*)::int) into already from jsonb_to_recordset(existing) b(class_id uuid,subject_id uuid,teacher_user_id uuid,branch_id uuid,room text,weekday integer,begins_at timestamptz,ends_at timestamptz)
    where b.class_id=req.class_id and b.subject_id=req.subject_id and b.branch_id=p_branch_id and b.teacher_user_id=any(req.teachers)
      and b.weekday in(select value::int from jsonb_array_elements_text(cfg->'days'))
      and (b.begins_at at time zone zone)::date=(b.ends_at at time zone zone)::date
      and (b.begins_at at time zone zone)::time>=d1 and (b.ends_at at time zone zone)::time<=d2
      and b.ends_at-b.begins_at=make_interval(mins=>mins)
      and not schools_private.period_hits_break(cfg,b.begins_at,b.ends_at,zone)
      and exists(select from public.school_timetable_rooms rr where rr.school_id=p_school_id and rr.branch_id=p_branch_id and rr.room_key=b.room and rr.available)
      and b.begins_at>=(p_from::timestamp at time zone zone) and b.begins_at<(p_until::timestamp at time zone zone);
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
    w.begins_at,r.room_key,u.teacher limit 1;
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

create or replace function schools_private.repeat_timetable_month(p_school uuid, p_branch uuid, p_month date, p_pattern jsonb)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
 with context as materialized (
  select schools_private.planning_zone(p_school) as zone,schools_private.canonical_timetable_config(p_school,p_branch,p.config) as config
  from public.school_timetable_plans p where p.school_id=p_school and p.branch_id=p_branch
 ), proposed as materialized (
  select d.day,p.*,((d.day+p.starts) at time zone c.zone) as begins_at,((d.day+p.ends) at time zone c.zone) as ends_at,c.zone,c.config
  from context c cross join lateral (
   select p_month+i as day from generate_series(0,((date_trunc('month',p_month)::date+interval '1 month')::date-p_month)-1) i
  ) d join jsonb_to_recordset(p_pattern) p(class_id uuid,subject_id uuid,teacher_user_id uuid,room text,weekday int,starts time,ends time)
   on p.weekday=extract(isodow from d.day)::int
 ), evaluated as materialized (
  select q.*,coalesce(c.name,'Class removed') as class_name,coalesce(s.name,'Subject removed') as subject_name,
   coalesce(nullif(btrim(sd.display_name),''),case when u.email_confirmed_at is not null then nullif(split_part(u.email,'@',1),'') end,'Teacher') as teacher_name,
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
  left join auth.users u on u.id=q.teacher_user_id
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
$function$;

create or replace function schools_private.preview_timetable_period(p_school_id uuid,p_branch_id uuid,p_mode text,p_start date)
returns jsonb language plpgsql stable security definer set search_path to '' as $$
declare zone text; d date; first_monday date; next_month date; work jsonb; tpl jsonb; allslots jsonb:='[]'; missing jsonb:='[]'; carried int:=0; config jsonb; rev int; t date;
begin
 if not schools_private.planner_allowed(p_school_id) or not exists(select from public.school_branches where school_id=p_school_id and id=p_branch_id) then raise exception 'Branch timetable unavailable' using errcode='42501';end if;
 if p_mode='weekly' then return schools_private.preview_auto_timetable(p_school_id,p_branch_id,p_start);end if;
 zone:=schools_private.planning_zone(p_school_id);t:=(statement_timestamp() at time zone zone)::date;
 if p_mode is null or p_mode not in ('monthly','rolling') or p_start is null or not isfinite(p_start)
  or (p_mode='rolling' and p_start<t)
  or (p_mode='monthly' and (extract(day from p_start)<>1 or p_start<date_trunc('month',t)::date)) or p_start>t+145 then
  raise exception 'Choose a start date from today through the next 145 days, in school time' using errcode='22023';end if;
 select schools_private.canonical_timetable_config(p_school_id,p_branch_id,p.config),p.version into config,rev from public.school_timetable_plans p where school_id=p_school_id and branch_id=p_branch_id;
 if config is null then raise exception 'Save the branch settings first' using errcode='22023';end if;
 next_month:=(date_trunc('month',p_start)::date+interval '1 month')::date;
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
 d:=date_trunc('week',p_start+6)::date;
 -- Use a genuinely full week for the template, even at a month boundary.
 if d=t and statement_timestamp()>(d::timestamp at time zone zone) then d:=d+7;end if;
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
    and extract(isodow from l.begins_at at time zone zone)::int in(select value::int from jsonb_array_elements_text(config->'days'))
    and (l.begins_at at time zone zone)::time >= (config->>'start')::time
    and (l.ends_at at time zone zone)::time <= (config->>'end')::time
    and (l.ends_at-l.begins_at) = make_interval(mins=>(config->>'minutes')::int)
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
 if jsonb_array_length(tpl)=0 then return jsonb_build_object('version',rev,'time_zone',zone,'already',0,'slots','[]'::jsonb,'missing',work->'missing','mode',p_mode,'pattern',schools_private.label_rolling_pattern(p_school_id,p_branch_id,tpl));end if;
 work:=schools_private.repeat_timetable_month(p_school_id,p_branch_id,p_start,tpl)||jsonb_build_object('template_missing',work->'missing');
 return work||jsonb_build_object('version',rev,'time_zone',zone,'mode',p_mode,'pattern',schools_private.label_rolling_pattern(p_school_id,p_branch_id,tpl),'pattern_week',d);
end $$;

create or replace function schools_private.timetable_draft_checkout(p_school_id uuid,p_branch_id uuid,p_action text,p_revision integer default null,p_input jsonb default '{}'::jsonb)
returns jsonb language plpgsql security definer set search_path to '' as $$
declare old public.school_timetable_drafts%rowtype; payload jsonb; cfg jsonb; cfg_version int; zone text; mode text; start_on date; limit_on date;
 entries jsonb; normalized jsonb; invalid int; entry_count int; n int; sunday date:=date '2030-01-06'; original_missing jsonb; draft_key uuid;
begin
 if not coalesce(schools_private.planner_allowed(p_school_id),false) or not exists(select from public.school_branches b where b.school_id=p_school_id and b.id=p_branch_id) then
  raise exception 'Branch timetable unavailable' using errcode='42501';end if;
 if p_action='read' then
  select * into old from public.school_timetable_drafts where school_id=p_school_id and branch_id=p_branch_id;
  return case when not found then null else jsonb_build_object('revision',old.revision,'draft_id',old.draft_id,'mode',old.mode,'start',old.start_on,'draft',case when old.mode='rolling' then old.body||jsonb_build_object('pattern',schools_private.label_rolling_pattern(p_school_id,p_branch_id,old.body->'pattern')) else old.body end,'updated_at',old.updated_at) end;
 end if;
 if p_action not in ('generate','save','publish') or p_action is null or jsonb_typeof(p_input) is distinct from 'object' or pg_column_size(p_input)>2000000 then
  raise exception 'Invalid draft request' using errcode='22023';end if;
 perform pg_advisory_xact_lock(hashtextextended(p_school_id::text,8141));
 select * into old from public.school_timetable_drafts where school_id=p_school_id and branch_id=p_branch_id;
 if coalesce(old.revision,0) is distinct from p_revision or (old.draft_id is not null and old.draft_id::text is distinct from p_input->>'draft_id') then raise exception 'This draft changed. Reopen it before continuing.' using errcode='40001';end if;
 if p_action='generate' then
  mode:=p_input->>'mode';start_on:=(p_input->>'start')::date;
  payload:=schools_private.preview_timetable_period(p_school_id,p_branch_id,mode,start_on);
  draft_key:=gen_random_uuid();
  insert into public.school_timetable_drafts(school_id,branch_id,revision,draft_id,mode,start_on,body,updated_at)
  values(p_school_id,p_branch_id,coalesce(old.revision,0)+1,draft_key,mode,start_on,payload,statement_timestamp())
  on conflict(school_id,branch_id) do update set revision=excluded.revision,draft_id=excluded.draft_id,mode=excluded.mode,start_on=excluded.start_on,body=excluded.body,updated_at=excluded.updated_at;
  return jsonb_build_object('revision',coalesce(old.revision,0)+1,'draft_id',draft_key,'mode',mode,'start',start_on,'draft',payload);
 end if;
 if old.revision is null then raise exception 'Generate a draft first' using errcode='22023';end if;
 mode:=old.mode;start_on:=old.start_on;limit_on:=case when mode='weekly' then start_on+7 else (date_trunc('month',start_on)::date+interval '1 month')::date end;
 select schools_private.canonical_timetable_config(p_school_id,p_branch_id,p.config),p.version into cfg,cfg_version from public.school_timetable_plans p where p.school_id=p_school_id and p.branch_id=p_branch_id;
 zone:=schools_private.planning_zone(p_school_id);
 if mode='rolling' and p_action='publish' and start_on<(statement_timestamp() at time zone zone)::date then
  raise exception 'The start date has passed. Generate a new draft from today or a future date.' using errcode='22023';end if;
 if cfg_version is distinct from (old.body->>'version')::int or zone is distinct from old.body->>'time_zone' then
  raise exception 'Settings have changed; generate a new draft.' using errcode='40001';end if;
 entries:=case when p_action='save' then p_input->'entries' when mode='rolling' then old.body->'pattern' else old.body->'slots' end;
 if jsonb_typeof(entries) is distinct from 'array' or jsonb_array_length(entries)>2100 or (mode='rolling' and jsonb_array_length(entries)>350) then
  raise exception 'Invalid draft periods' using errcode='22023';end if;
 if p_action='publish' and jsonb_array_length(entries)=0 then raise exception 'No periods to publish' using errcode='22023';end if;

 with raw as materialized (
  select r.*, e.ord from jsonb_array_elements(entries) with ordinality as e(item,ord)
   cross join lateral jsonb_to_record(e.item) as r(class_id uuid,subject_id uuid,teacher_user_id uuid,room text,begins_at timestamptz,ends_at timestamptz,weekday int,starts time,ends time)
 ), resolved as materialized (
  select a.*, c.name class_name, s.name subject_name, coalesce(sd.display_name,'Teacher') teacher_name,
   case when mode='rolling' then sunday+a.weekday else (a.begins_at at time zone zone)::date end as period_day,
   case when mode='rolling' then a.starts else (a.begins_at at time zone zone)::time end start_time,
   case when mode='rolling' then a.ends else (a.ends_at at time zone zone)::time end end_time,
   exists(select from jsonb_to_recordset(cfg->'qualifications') z(class_id uuid,subject_id uuid,teacher_user_id uuid)
   where (z.class_id,z.subject_id,z.teacher_user_id)=(a.class_id,a.subject_id,a.teacher_user_id)) eligible,
   r.available, m.active
  from raw a
  left join public.school_classes c on c.school_id=p_school_id and c.branch_id=p_branch_id and c.id=a.class_id
  left join public.school_class_subjects cs on cs.school_id=p_school_id and cs.class_id=c.id and cs.subject_id=a.subject_id
  left join public.school_subjects s on s.school_id=p_school_id and s.id=cs.subject_id
  left join public.school_staff_directory sd on sd.school_id=p_school_id and sd.user_id=a.teacher_user_id
  left join public.school_timetable_rooms r on r.school_id=p_school_id and r.branch_id=p_branch_id and r.room_key=lower(btrim(a.room))
  left join public.school_memberships m on m.school_id=p_school_id and m.user_id=a.teacher_user_id and m.role='teacher'
 ), valid as materialized (
  select a.*,
   (a.class_name is not null and a.subject_name is not null and a.eligible and a.available is true and a.active is true
    and a.start_time>=(cfg->>'start')::time and a.end_time<=(cfg->>'end')::time and a.end_time>a.start_time
    and (cfg->>'break_start' is null or a.start_time>=(cfg->>'break_end')::time or a.end_time<=(cfg->>'break_start')::time)
    and extract(isodow from a.period_day)::int in(select value::int from jsonb_array_elements_text(cfg->'days'))
    and (case when mode='rolling' then a.weekday between 1 and 7
      else a.period_day>=start_on and a.period_day<limit_on and a.begins_at>=statement_timestamp() and a.ends_at>a.begins_at
       and (a.ends_at at time zone zone)::date=a.period_day end)) as acceptable
  from resolved a
 )
 select count(*),count(*) filter(where a.acceptable is not true
   or exists(select from valid b where b.ord<a.ord and b.period_day=a.period_day
    and (b.class_id=a.class_id or b.teacher_user_id=a.teacher_user_id or lower(btrim(b.room))=lower(btrim(a.room)))
    and b.start_time<a.end_time and a.start_time<b.end_time)
   or (mode<>'rolling' and exists(select from public.school_lessons l where l.school_id=p_school_id
    and (l.class_id=a.class_id or l.teacher_user_id=a.teacher_user_id or (l.branch_id=p_branch_id and l.room=lower(btrim(a.room))))
    and l.begins_at<a.ends_at and a.begins_at<l.ends_at))),
  coalesce(jsonb_agg(case when mode='rolling' then
   jsonb_build_object('class_id',a.class_id,'subject_id',a.subject_id,'teacher_user_id',a.teacher_user_id,'room',lower(btrim(a.room)),
    'weekday',a.weekday,'starts',a.start_time,'ends',a.end_time,'class_name',a.class_name,'subject_name',a.subject_name,'teacher_name',a.teacher_name)
   else jsonb_build_object('class_id',a.class_id,'subject_id',a.subject_id,'teacher_user_id',a.teacher_user_id,'room',lower(btrim(a.room)),
    'begins_at',a.begins_at,'ends_at',a.ends_at,'class_name',a.class_name,'subject_name',a.subject_name,'teacher_name',a.teacher_name,
    'branch_id',p_branch_id,'weekday',extract(isodow from a.period_day)::int) end order by a.ord),'[]')
 into entry_count,invalid,normalized from valid a;
 if invalid>0 then raise exception 'One or more periods clash, use an unavailable teacher or room, or fall outside teaching time.' using errcode='P0007';end if;

 if mode='rolling' then
  payload:=schools_private.repeat_timetable_month(p_school_id,p_branch_id,start_on,normalized)
    ||jsonb_build_object('version',cfg_version,'time_zone',zone,'mode','rolling','pattern',normalized,
      'template_missing',coalesce(old.body->'template_missing','[]'::jsonb),'pattern_week',old.body->'pattern_week');
 else
  payload:=old.body||jsonb_build_object('slots',normalized);
 end if;

 if p_action='save' then
  update public.school_timetable_drafts set revision=old.revision+1,body=payload,updated_at=statement_timestamp()
  where school_id=p_school_id and branch_id=p_branch_id;
  return jsonb_build_object('revision',old.revision+1,'draft_id',old.draft_id,'mode',mode,'start',start_on,'draft',payload);
 end if;
 if mode='rolling' then
  if old.body->'slots' is distinct from payload->'slots' or old.body->'missing' is distinct from payload->'missing' or old.body->'already' is distinct from payload->'already' then
   raise exception 'Dates changed since review. Save the draft and review the new dates before publishing.' using errcode='40001';end if;
  if not schools_private.rolling_worker_ready() then raise exception 'The rolling scheduler is not active.' using errcode='P0006';end if;
  if exists(select from public.school_rolling_timetables where school_id=p_school_id and branch_id=p_branch_id and active) then
   raise exception 'Stop the existing rolling timetable before publishing another.' using errcode='P0006';end if;
 end if;
 if mode<>'rolling' and jsonb_array_length(payload->'slots')=0 then raise exception 'No new periods to publish' using errcode='22023';end if;
 n:=case when jsonb_array_length(payload->'slots')=0 then 0 else schools_private.insert_period_plan(p_school_id,payload->'slots') end;
 if mode='rolling' then
  insert into public.school_rolling_timetables(school_id,branch_id,pattern,next_month,actor_id,last_month,last_added,active,starts_on)
  values(p_school_id,p_branch_id,normalized,limit_on,auth.uid(),date_trunc('month',start_on)::date,n,true,start_on)
  on conflict(school_id,branch_id) do update set pattern=excluded.pattern,next_month=excluded.next_month,actor_id=excluded.actor_id,
   starts_on=excluded.starts_on,last_month=excluded.last_month,last_added=excluded.last_added,active=true,last_skipped=0,last_note=null,checked_at=null;
 end if;
 delete from public.school_timetable_drafts where school_id=p_school_id and branch_id=p_branch_id;
 return jsonb_build_object('published',n,'rolling',mode='rolling');
end $$;

create or replace function schools_private.rolling_timetable_control(p_school_id uuid,p_branch_id uuid,p_stop boolean default false)
returns jsonb language plpgsql security definer set search_path to '' as $$
declare row public.school_rolling_timetables%rowtype;
begin
 if not schools_private.planner_allowed(p_school_id) or not exists(select from public.school_branches where school_id=p_school_id and id=p_branch_id) then raise exception 'Branch timetable unavailable' using errcode='42501';end if;
 if p_stop then
  perform pg_advisory_xact_lock(hashtextextended(p_school_id::text,8141));
  update public.school_rolling_timetables set active=false,last_note='Stopped; the timetable is hidden. Previously published periods and attendance were kept.' where school_id=p_school_id and branch_id=p_branch_id and active;
 end if;
 select * into row from public.school_rolling_timetables where school_id=p_school_id and branch_id=p_branch_id;
 return jsonb_build_object('active',coalesce(row.active,false),'starts_on',row.starts_on,'next_month',row.next_month,'last_month',row.last_month,
  'last_added',row.last_added,'last_skipped',row.last_skipped,'last_note',row.last_note,'checked_at',row.checked_at);
end $$;

revoke execute on function public.schools_publish_timetable_period(uuid,uuid,text,date,jsonb) from public,anon,authenticated;
revoke execute on function schools_private.publish_timetable_period(uuid,uuid,text,date,jsonb) from public,anon,authenticated;

commit;
