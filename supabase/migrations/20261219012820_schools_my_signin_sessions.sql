begin;

-- Read only a narrow derived shape from Auth. auth.sessions stays private; no row
-- identifiers, tokens, raw User-Agent, IP address, or arbitrary label is returned.
create function schools_private.my_signin_sessions()
returns jsonb language plpgsql stable security definer set search_path='' set timezone='UTC' as $$
declare
 actor uuid:=(select auth.uid());
 session_claim text:=(select auth.jwt()->>'session_id');
 session_key uuid;
begin
 if actor is null or coalesce((select auth.jwt()->>'is_anonymous'),'false')='true'
  or session_claim is null or session_claim !~* '^[a-f0-9]{8}(-[a-f0-9]{4}){3}-[a-f0-9]{12}$' then
  raise exception 'A current sign-in session is required' using errcode='42501';
 end if;
 session_key:=session_claim::uuid;
 if not exists(select from auth.sessions s where s.user_id=actor and s.id=session_key
   and (s.not_after is null or s.not_after>statement_timestamp())) then
  raise exception 'A current sign-in session is required' using errcode='42501';
 end if;
 return (
  with recent as materialized (
   select s.id,s.created_at,s.refreshed_at,left(lower(coalesce(s.user_agent,'')),512) agent,
    s.id=session_key as is_current
   from auth.sessions s
   where s.user_id=actor and (s.not_after is null or s.not_after>statement_timestamp())
   order by (s.id=session_key) desc,coalesce(s.refreshed_at,s.created_at) desc nulls last,s.id limit 21
  ), page as (
   select *,row_number() over(order by is_current desc,coalesce(refreshed_at,created_at) desc nulls last,id) rank from recent
  )
  select jsonb_build_object('has_more',count(*)>20,'sessions',coalesce(jsonb_agg(jsonb_build_object(
   'current',is_current,'created_at',created_at,'last_refreshed_at',refreshed_at,
   'device',case
    when agent like '%iphone%' then 'iphone' when agent like '%ipad%' then 'ipad'
    when agent like '%android%' then 'android' when agent like '%windows%' then 'windows'
    when agent like '%macintosh%' or agent like '%mac os x%' then 'mac'
    when agent like '%cros%' then 'chromeos' when agent like '%linux%' then 'linux' else 'unknown' end,
   'browser',case
    when agent similar to '%(edg/|edgios/|edga/|edge/)%' then 'edge'
    when agent similar to '%(opr/|opios/|opera/)%' then 'opera'
    when agent like '%samsungbrowser/%' then 'samsung'
    when agent similar to '%(firefox/|fxios/)%' then 'firefox'
    when agent similar to '%(chrome/|crios/|chromium/)%' then 'chrome'
    when agent like '%safari/%' and agent like '%version/%' then 'safari' else 'unknown' end
   ) order by rank) filter(where rank<=20),'[]'::jsonb))
  from page
 );
end $$;
revoke all on function schools_private.my_signin_sessions() from public,anon,authenticated,service_role;
grant execute on function schools_private.my_signin_sessions() to authenticated;
create function public.schools_my_signin_sessions()
returns jsonb language sql stable security invoker set search_path='' as $$
 select schools_private.my_signin_sessions()
$$;
revoke all on function public.schools_my_signin_sessions() from public,anon,authenticated,service_role;
grant execute on function public.schools_my_signin_sessions() to authenticated;
notify pgrst,'reload schema';
commit;
