-- The known, already-public Dawn HTML routes are distinct from owner-published
-- /school/* pages. Do not grant legacy collection to arbitrary slugs or editor drafts.
-- Origin is a browser source guard, not an identity or bot-proof signal.
create function public.schools_record_dawn_static_site_event(
 p_route text,p_event text,p_analytics_consent boolean,p_bucket text default null
) returns jsonb language plpgsql security definer set search_path='' as $$
declare
 v_today date:=(statement_timestamp() at time zone 'UTC')::date;
 v_school uuid;
 v_page text;
 v_key text;
 v_origin text;
 v_accepted constant jsonb:='{"accepted":true}';
 v_rejected constant jsonb:='{"accepted":false}';
begin
 if p_analytics_consent is distinct from true or p_route is null or octet_length(p_route)>64
  or p_event is null or p_event not in ('page_visit','scroll','active_time')
  or (p_event='page_visit' and p_bucket is not null)
  or (p_event='scroll' and (p_bucket is null or p_bucket not in ('25','50','75','100')))
  or (p_event='active_time' and (p_bucket is null or p_bucket not in ('15-29s','30-59s','60s+')))
 then return v_rejected; end if;

 begin
  v_origin:=nullif(current_setting('request.headers',true),'')::jsonb->>'origin';
 exception when invalid_text_representation then
  return v_rejected;
 end;
 if v_origin is distinct from 'https://schools-workspace-live.pages.dev' then return v_rejected; end if;

 v_page:=case regexp_replace(p_route,'\.html$','')
  when '/dawn-science-school' then 'home'
  when '/dawn-science-school-about' then 'about'
  when '/dawn-science-school-branches' then 'branches'
  when '/dawn-science-school-admissions' then 'admissions'
  when '/dawn-science-school-jobs' then 'jobs'
  when '/dawn-science-school-contact' then 'contact'
  else null end;
 if v_page is null then return v_rejected; end if;
 select s.id into v_school from public.schools s where s.slug='dsc' and s.status='active'
  and not exists(select 1 from public.schools z where z.slug=s.slug and z.id<>s.id);
 if v_school is null then return v_rejected; end if;

 -- The same school/day cap and retention ring used by the canonical recorder.
 v_key:=v_page||'|'||p_event||'|'||coalesce(p_bucket,'');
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
revoke all on function public.schools_record_dawn_static_site_event(text,text,boolean,text) from public,anon,authenticated,service_role;
grant execute on function public.schools_record_dawn_static_site_event(text,text,boolean,text) to anon,authenticated;
