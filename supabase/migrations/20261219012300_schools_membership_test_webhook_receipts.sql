begin;
create table schools_private.membership_stripe_test_receipts (
 event_id text primary key check(event_id ~ '^evt_[A-Za-z0-9_]{1,146}$'),
 event_type text not null,
 stripe_created bigint not null check(stripe_created between 1 and 4102444800),
 stripe_object_id text not null check(stripe_object_id ~ '^[A-Za-z0-9_]{5,150}$'),
 received_at timestamptz not null default now(),
 check((event_type='checkout.session.completed' and stripe_object_id ~ '^cs_test_[A-Za-z0-9_]+$') or
       (event_type in ('invoice.paid','invoice.payment_failed') and stripe_object_id ~ '^in_[A-Za-z0-9_]+$') or
       (event_type in ('customer.subscription.created','customer.subscription.updated','customer.subscription.deleted') and stripe_object_id ~ '^sub_[A-Za-z0-9_]+$'))
);
alter table schools_private.membership_stripe_test_receipts enable row level security;
revoke all on schools_private.membership_stripe_test_receipts from public,anon,authenticated,service_role;

create function public.schools_record_membership_test_stripe_event(
 p_event_id text,p_event_type text,p_stripe_created bigint,p_stripe_object_id text
) returns boolean language plpgsql volatile security definer set search_path='' as $$
begin
 insert into schools_private.membership_stripe_test_receipts(event_id,event_type,stripe_created,stripe_object_id)
 values(p_event_id,p_event_type,p_stripe_created,p_stripe_object_id)
 on conflict(event_id) do nothing;
 return found;
end $$;
revoke all on function public.schools_record_membership_test_stripe_event(text,text,bigint,text) from public,anon,authenticated,service_role;
grant execute on function public.schools_record_membership_test_stripe_event(text,text,bigint,text) to service_role;
notify pgrst,'reload schema';
commit;
