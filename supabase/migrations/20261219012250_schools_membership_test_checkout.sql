begin;
create table schools_private.membership_stripe_test_prices (
 plan_id uuid primary key references schools_private.subscription_plans(id),
 stripe_price_id text not null unique check(stripe_price_id ~ '^price_[A-Za-z0-9]{1,120}$'),
 amount_minor bigint not null check(amount_minor>0),
 currency text not null check(currency ~ '^[A-Z]{3}$')
);
alter table schools_private.membership_stripe_test_prices enable row level security;
revoke all on schools_private.membership_stripe_test_prices from public,anon,authenticated,service_role;

create function schools_private.membership_checkout_test_actor_allowed(p_actor uuid,p_school uuid)
returns boolean language sql stable security definer set search_path='' as $$
 select exists(select from public.school_memberships m join public.schools s on s.id=m.school_id
   where m.school_id=p_school and m.user_id=p_actor and m.role='owner' and m.active and s.status='active')
 and not exists(select from public.school_plan_assignments a where a.school_id=p_school and a.ended_at is null
   and a.ends_on>schools_private.membership_today())
 and not exists(select from schools_private.plan_requests r where r.school_id=p_school and r.status='pending')
$$;
revoke all on function schools_private.membership_checkout_test_actor_allowed(uuid,uuid) from public,anon,authenticated,service_role;

-- JWT boundary exposes only the verified caller's ID; there is no Stripe mapping grant.
create function public.schools_membership_test_checkout_actor(p_school_id uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare actor uuid:=auth.uid();
begin
 if actor is null or (select auth.jwt()->>'aal') is distinct from 'aal2'
   or not schools_private.membership_checkout_test_actor_allowed(actor,p_school_id) then
  raise exception 'Eligible verified school owner required' using errcode='42501';end if;
 return jsonb_build_object('actor_id',actor);
end $$;
revoke all on function public.schools_membership_test_checkout_actor(uuid) from public,anon,authenticated,service_role;
grant execute on function public.schools_membership_test_checkout_actor(uuid) to authenticated;

-- Only the trusted Edge Function's service role can see approved test price IDs.
-- Recheck active ownership and eligibility; the actor came from the AAL2 JWT RPC above.
create function public.schools_membership_test_checkout_price(p_actor uuid,p_school_id uuid,p_plan_id uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare result jsonb;
begin
 if not schools_private.membership_checkout_test_actor_allowed(p_actor,p_school_id) then
  raise exception 'Eligible verified school owner required' using errcode='42501';end if;
 select jsonb_build_object('price_id',b.stripe_price_id,'amount_minor',b.amount_minor,'currency',b.currency)
 into result from schools_private.membership_stripe_test_prices b join schools_private.subscription_plans p on p.id=b.plan_id
 where p.id=p_plan_id and p.status='active' and p.billing_interval='monthly' and p.price_minor=b.amount_minor and p.currency=b.currency;
 if not found then raise exception 'No approved monthly test Price' using errcode='22023';end if;
 return result;
end $$;
revoke all on function public.schools_membership_test_checkout_price(uuid,uuid,uuid) from public,anon,authenticated,service_role;
grant execute on function public.schools_membership_test_checkout_price(uuid,uuid,uuid) to service_role;
notify pgrst,'reload schema';
commit;
