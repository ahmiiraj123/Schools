begin;
-- Month remains a server-side ledger key, never a setting staff have to enter.
create function schools_private.save_class_monthly_fee(p_school uuid,p_class uuid,p_amount_minor bigint)
returns integer language plpgsql security definer set search_path='' as $$
declare month_start date;
begin
 if not coalesce(schools_private.has_role(p_school,array['owner','administrator']::public.school_role[]),false) then
  raise exception 'Only the owner or an administrator can set class fees' using errcode='42501';end if;
 month_start:=date_trunc('month',statement_timestamp() at time zone schools_private.planning_zone(p_school))::date;
 perform pg_advisory_xact_lock(hashtextextended(p_school::text||':monthly-fees',0));
 -- A newly saved ongoing rate supersedes prior future settings for this class.
 -- Any past rate or issued invoice remains untouched.
 delete from public.school_class_monthly_fees
 where school_id=p_school and class_id=p_class and starts_month>month_start;
 return schools_private.set_monthly_class_fee(p_school,p_class,month_start,p_amount_minor);
end $$;
revoke all on function schools_private.save_class_monthly_fee(uuid,uuid,bigint) from public,anon,authenticated;
grant execute on function schools_private.save_class_monthly_fee(uuid,uuid,bigint) to authenticated;

create function public.schools_save_class_monthly_fee(p_school_id uuid,p_class_id uuid,p_amount_minor bigint)
returns integer language sql security invoker set search_path='' as $$
 select schools_private.save_class_monthly_fee(p_school_id,p_class_id,p_amount_minor)
$$;
revoke all on function public.schools_save_class_monthly_fee(uuid,uuid,bigint) from public,anon,authenticated;
grant execute on function public.schools_save_class_monthly_fee(uuid,uuid,bigint) to authenticated;
commit;
