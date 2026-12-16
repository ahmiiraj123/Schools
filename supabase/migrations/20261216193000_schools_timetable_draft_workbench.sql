begin;
create table public.school_timetable_drafts(
 school_id uuid not null,branch_id uuid not null,revision integer not null default 1,draft_id uuid not null default gen_random_uuid(),
 mode text not null check(mode in ('weekly','monthly','rolling')), start_on date not null,
 body jsonb not null, updated_at timestamptz not null default now(),
 primary key(school_id,branch_id),
 foreign key(school_id,branch_id) references public.school_branches(school_id,id) on delete cascade
);
alter table public.school_timetable_drafts enable row level security;
revoke all on public.school_timetable_drafts from public,anon,authenticated;

create function schools_private.timetable_draft_checkout(p_school_id uuid,p_branch_id uuid,p_action text,p_revision integer default null,p_input jsonb default '{}'::jsonb)
returns jsonb language plpgsql security definer set search_path to '' as $$
declare old public.school_timetable_drafts%rowtype; payload jsonb; cfg jsonb; cfg_version int; zone text; mode text; start_on date; limit_on date;
 entries jsonb; normalized jsonb; invalid int; entry_count int; n int; sunday date:=date '2030-01-06'; original_missing jsonb; draft_key uuid;
begin
 if not coalesce(schools_private.planner_allowed(p_school_id),false) or not exists(select from public.school_branches b where b.school_id=p_school_id and b.id=p_branch_id) then
  raise exception 'Branch timetable unavailable' using errcode='42501';end if;
 if p_action='read' then
  select * into old from public.school_timetable_drafts where school_id=p_school_id and branch_id=p_branch_id;
  return case when not found then null else jsonb_build_object('revision',old.revision,'draft_id',old.draft_id,'mode',old.mode,'start',old.start_on,'draft',old.body,'updated_at',old.updated_at) end;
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
 mode:=old.mode;start_on:=old.start_on;limit_on:=case when mode='weekly' then start_on+7 else (start_on+interval '1 month')::date end;
 select p.config,p.version into cfg,cfg_version from public.school_timetable_plans p where p.school_id=p_school_id and p.branch_id=p_branch_id;
 zone:=schools_private.planning_zone(p_school_id);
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
  if old.body->'slots' is distinct from payload->'slots' or old.body->'missing' is distinct from payload->'missing' then
   raise exception 'Dates changed since review. Save the draft and review the new dates before publishing.' using errcode='40001';end if;
  if to_regclass('cron.job') is null or exists(select from public.school_rolling_timetables where school_id=p_school_id and branch_id=p_branch_id and active) then
   raise exception 'Stop the existing rolling timetable before publishing another.' using errcode='P0006';end if;
 end if;
 if jsonb_array_length(payload->'slots')=0 then raise exception 'No new periods to publish' using errcode='22023';end if;
 n:=schools_private.insert_period_plan(p_school_id,payload->'slots');
 if mode='rolling' then
  insert into public.school_rolling_timetables(school_id,branch_id,pattern,next_month,actor_id,last_month,last_added,active)
  values(p_school_id,p_branch_id,normalized,(start_on+interval '1 month')::date,auth.uid(),start_on,n,true)
  on conflict(school_id,branch_id) do update set pattern=excluded.pattern,next_month=excluded.next_month,actor_id=excluded.actor_id,
   last_month=excluded.last_month,last_added=excluded.last_added,active=true,last_skipped=0,last_note=null,checked_at=null;
 end if;
 delete from public.school_timetable_drafts where school_id=p_school_id and branch_id=p_branch_id;
 return jsonb_build_object('published',n,'rolling',mode='rolling');
end $$;
revoke all on function schools_private.timetable_draft_checkout(uuid,uuid,text,integer,jsonb) from public,anon;
grant execute on function schools_private.timetable_draft_checkout(uuid,uuid,text,integer,jsonb) to authenticated;
create function public.schools_timetable_draft_checkout(p_school_id uuid,p_branch_id uuid,p_action text,p_revision integer default null,p_input jsonb default '{}'::jsonb)
returns jsonb language sql security invoker set search_path to '' as $$
 select schools_private.timetable_draft_checkout(p_school_id,p_branch_id,p_action,p_revision,p_input)
$$;
revoke all on function public.schools_timetable_draft_checkout(uuid,uuid,text,integer,jsonb) from public,anon;
grant execute on function public.schools_timetable_draft_checkout(uuid,uuid,text,integer,jsonb) to authenticated;

create function public.schools_timetable_week_view(p_school_id uuid,p_branch_id uuid default null,p_from date default null)
returns jsonb language plpgsql stable security invoker set search_path to '' as $$
declare zone text; since date; is_pupil boolean;
begin
 if not coalesce(schools_private.has_role(p_school_id),false) then raise exception 'School timetable access required' using errcode='42501'; end if;
 zone:=schools_private.planning_zone(p_school_id);
 since:=coalesce(p_from,date_trunc('week',statement_timestamp() at time zone zone)::date);
 if not isfinite(since) or abs(since-(statement_timestamp() at time zone zone)::date)>730 then raise exception 'Invalid timetable date' using errcode='22023';end if;
 is_pupil:=schools_private.has_role(p_school_id,array['student']::public.school_role[]) and not schools_private.has_role(p_school_id,array_remove(enum_range(null::public.school_role),'student'::public.school_role));
 return jsonb_build_object('from',since,'through',since+6,'time_zone',zone,
  'slots',coalesce((
   select jsonb_agg(to_jsonb(q) order by q.begins_at,q.class_id,q.subject_name)
   from (
    select l.class_id,c.name class_name,b.name branch_name,s.name subject_name,coalesce(d.display_name,'') teacher_name,l.room,l.begins_at,l.ends_at
    from public.school_lessons l join public.school_classes c on c.school_id=l.school_id and c.id=l.class_id
    join public.school_branches b on b.school_id=c.school_id and b.id=c.branch_id
    join public.school_subjects s on s.school_id=l.school_id and s.id=l.subject_id
    left join public.school_staff_directory d on d.school_id=l.school_id and d.user_id=l.teacher_user_id
    where l.school_id=p_school_id and (p_branch_id is null or l.branch_id=p_branch_id)
     and l.begins_at>=(since::timestamp at time zone zone) and l.begins_at<((since+7)::timestamp at time zone zone)
     and (not is_pupil or exists(select from public.school_students st where st.school_id=l.school_id and st.class_id=l.class_id and st.user_id=(select auth.uid())))
    order by l.begins_at,l.id limit 1601
   ) q),'[]'::jsonb));
end $$;
revoke all on function public.schools_timetable_week_view(uuid,uuid,date) from public,anon;
grant execute on function public.schools_timetable_week_view(uuid,uuid,date) to authenticated;
commit;
