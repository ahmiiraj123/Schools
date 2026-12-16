create function schools_private.admin_request_counts() returns jsonb
language plpgsql stable security definer set search_path='' as $$
begin
 if not schools_private.operator() then raise exception 'Platform authorization required' using errcode='42501'; end if;
 return (with platform_queue(request_kind, pending_count) as (
   select 'membership'::text,count(*)::bigint from schools_private.plan_requests where status='pending'
 ) select jsonb_build_object('total',sum(pending_count)::bigint) || jsonb_object_agg(request_kind,pending_count) from platform_queue);
end $$;
create function public.schools_admin_request_counts() returns jsonb
language sql stable security invoker set search_path='' as $$select schools_private.admin_request_counts()$$;
revoke all on function schools_private.admin_request_counts(),public.schools_admin_request_counts() from public,anon,authenticated;
grant execute on function schools_private.admin_request_counts(),public.schools_admin_request_counts() to authenticated;

