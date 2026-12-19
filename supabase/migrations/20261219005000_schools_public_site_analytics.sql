-- Anonymous, consent-gated, event counts only. At most 30 UTC day-slot rows
-- per school. No visitor tokens, user accounts, addresses, URLs or form values.
create table schools_private.public_site_analytics_days (
 school_id uuid not null references public.schools(id) on delete cascade,
 day_slot smallint not null check(day_slot between 0 and 29),
 day_key date not null,
 accepted_events integer not null check(accepted_events between 1 and 2500),
 counters jsonb not null check(jsonb_typeof(counters)='object'),
 primary key(school_id,day_slot),
 check(day_slot=((day_key-date '2000-01-01')%30+30)%30)
);
create index public_site_analytics_day_key_idx on schools_private.public_site_analytics_days(day_key);
alter table schools_private.public_site_analytics_days enable row level security;
revoke all on table schools_private.public_site_analytics_days from public,anon,authenticated,service_role;

create function public.schools_record_public_site_event(
 p_slug text,p_page text,p_event text,p_analytics_consent boolean,
 p_bucket text default null,p_submission_confirmed boolean default null
) returns jsonb language plpgsql security definer set search_path='' as $$
declare
 v_today date:=(statement_timestamp() at time zone 'UTC')::date;
 v_school uuid;
 v_page jsonb;
 v_key text;
 v_accepted jsonb:='{"accepted":true}';
 v_rejected jsonb:='{"accepted":false}';
begin
 if p_analytics_consent is distinct from true or p_slug is null or octet_length(p_slug)>80
  or p_slug!~'^[a-z0-9]+(-[a-z0-9]+)*$'
  or p_page is null or p_page not in ('home','about','branches','admissions','jobs','contact')
  or p_event is null or p_event not in ('page_visit','scroll','active_time','section_view','portal_visit','application_start','application_submit')
  or (p_bucket is not null and octet_length(p_bucket)>24)
  or (p_event in ('portal_visit','application_start','application_submit') and p_page not in ('admissions','jobs'))
  or (p_event='application_submit' and p_submission_confirmed is distinct from true)
  or (p_event<>'application_submit' and p_submission_confirmed is not null)
  or (p_event='scroll' and (p_bucket is null or p_bucket not in ('25','50','75','100')))
  or (p_event='active_time' and (p_bucket is null or p_bucket not in ('15-29s','30-59s','60s+')))
  or (p_event='section_view' and (p_bucket is null or not (p_bucket=any(schools_private.public_site_section_keys(p_page)))))
  or (p_event not in ('scroll','active_time','section_view') and p_bucket is not null)
 then return v_rejected; end if;

 -- Reuse public eligibility exactly: active, unique canonical slug, enabled site,
 -- and this exact page published. Never access any private editor draft.
 v_page:=public.schools_public_site_page(p_slug,p_page);
 if v_page is null or jsonb_typeof(v_page)<>'object' then return v_rejected; end if;
 if p_event='section_view' and not exists (
  select 1 from jsonb_array_elements(v_page->'sections') v where v.value->>'key'=p_bucket
 ) then return v_rejected; end if;
 select s.id into v_school from public.schools s where s.slug=p_slug and s.status='active';
 if v_school is null then return v_rejected; end if;

 v_key:=p_page||'|'||p_event||'|'||coalesce(p_bucket,'');
 insert into schools_private.public_site_analytics_days as day_total
   (school_id,day_slot,day_key,accepted_events,counters)
 values(v_school,((v_today-date '2000-01-01')%30+30)%30,v_today,1,jsonb_build_object(v_key,1))
 on conflict(school_id,day_slot) do update set
   day_key=excluded.day_key,
   accepted_events=case when day_total.day_key=v_today then day_total.accepted_events+1 else 1 end,
   counters=case when day_total.day_key=v_today then
    jsonb_set(day_total.counters,ARRAY[v_key],to_jsonb(coalesce((day_total.counters->>v_key)::integer,0)+1))
    else excluded.counters end
 where day_total.day_key<v_today or (day_total.day_key=v_today and day_total.accepted_events<2500);
 return case when found then v_accepted else v_rejected end;
end $$;
revoke all on function public.schools_record_public_site_event(text,text,text,boolean,text,boolean) from public,anon,authenticated,service_role;
grant execute on function public.schools_record_public_site_event(text,text,text,boolean,text,boolean) to anon;

create function public.schools_public_site_analytics(p_school_id uuid,p_days int default 30)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare
 v_today date:=(statement_timestamp() at time zone 'UTC')::date;
 v_start date;
begin
 if not coalesce(schools_private.has_role(p_school_id,ARRAY['owner']::public.school_role[]),false) then
  raise exception 'School website analytics unavailable' using errcode='42501';
 end if;
 if p_days is null or p_days not between 1 and 30 then
  raise exception 'Select between 1 and 30 days' using errcode='22023';
 end if;
 v_start:=v_today-(p_days-1);
 return jsonb_build_object(
  'from',v_start,'to',v_today,'time_zone','UTC','metric_kind','opted_in_browser_events',
  'days',coalesce((
   select jsonb_agg(jsonb_build_object('date',v_start+i.days,'events',coalesce((
    select jsonb_agg(jsonb_build_object(
     'page',split_part(e.key,'|',1),'event',split_part(e.key,'|',2),
     'bucket',nullif(split_part(e.key,'|',3),''),'count',e.value::integer
    ) order by e.key)
    from jsonb_each_text(a.counters) e
   ),'[]'::jsonb)) order by i.days)
   from generate_series(0,p_days-1) i(days)
   left join schools_private.public_site_analytics_days a on a.school_id=p_school_id
    and a.day_key=v_start+i.days
  ),'[]'::jsonb)
 );
end $$;
revoke all on function public.schools_public_site_analytics(uuid,integer) from public,anon,authenticated,service_role;
grant execute on function public.schools_public_site_analytics(uuid,integer) to authenticated;

-- Remove expired aggregates even for dormant sites on installations using
-- pg_cron. Without it, rolling slots still bound storage and reports never
-- return an expired day; schedule this private prune before enabling collection.
create function schools_private.prune_public_site_analytics() returns void
language sql set search_path='' as $$
 delete from schools_private.public_site_analytics_days
  where day_key<(statement_timestamp() at time zone 'UTC')::date-29;
$$;
revoke all on function schools_private.prune_public_site_analytics() from public,anon,authenticated,service_role;
do $$
begin
 if to_regclass('cron.job') is not null then
  perform cron.schedule('schools-prune-public-site-analytics','40 2 * * *','select schools_private.prune_public_site_analytics()');
 end if;
end $$;
