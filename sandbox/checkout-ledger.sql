begin;
create schema schools_checkout_sandbox;
revoke all on schema schools_checkout_sandbox from public, anon, authenticated, service_role;

create table schools_checkout_sandbox.quotes (
  id uuid primary key default gen_random_uuid(),
  school_id uuid not null,
  invoice_id uuid not null,
  payer_id uuid not null,
  amount integer not null check (amount between 50 and 99999999),
  currency text not null check (currency in ('gbp','usd','eur')),
  created_at timestamptz not null default clock_timestamp(),
  session_id text unique check (session_id ~ '^cs_test_[A-Za-z0-9]+$'),
  unique (school_id, invoice_id)
);
create table schools_checkout_sandbox.receipts (
  quote_id uuid primary key references schools_checkout_sandbox.quotes(id),
  event_id text not null unique check (event_id ~ '^evt_[A-Za-z0-9]+$'),
  session_id text not null unique check (session_id ~ '^cs_test_[A-Za-z0-9]+$'),
  intent_id text not null unique check (intent_id ~ '^pi_[A-Za-z0-9]+$'),
  amount integer not null,
  currency text not null,
  reconciled_at timestamptz not null default clock_timestamp()
);
alter table schools_checkout_sandbox.quotes enable row level security;
alter table schools_checkout_sandbox.receipts enable row level security;
revoke all on all tables in schema schools_checkout_sandbox from public, anon, authenticated, service_role;

create function public.sandbox_fee_quote(p_school uuid, p_invoice uuid)
returns table (quote_id uuid, amount integer, currency text, session_id text)
language plpgsql security definer set search_path = '' as $$
declare b record; q record; payer uuid := auth.uid();
begin
  if payer is null or not coalesce(schools_private.has_role(
      p_school,array['parent']::public.school_role[]),false) then
    raise exception 'Invoice unavailable' using errcode='42501';
  end if;
  select v.outstanding_minor, lower(v.currency) as currency into b
  from public.school_fee_balances v
  where v.school_id=p_school and v.id=p_invoice
  and exists (select 1 from schools_private.guardians g where
    g.school_id=p_school and g.student_id=v.student_id and g.guardian_user_id=payer);
  if not found or b.outstanding_minor is null or b.outstanding_minor not between 50 and 99999999
    or b.currency is null or b.currency not in ('gbp','usd','eur') then
    raise exception 'Invoice unavailable' using errcode='42501';
  end if;
  insert into schools_checkout_sandbox.quotes(school_id, invoice_id, payer_id, amount, currency)
  values(p_school,p_invoice,payer,b.outstanding_minor,b.currency)
  on conflict (school_id,invoice_id) do nothing;
  select z.* into strict q from schools_checkout_sandbox.quotes z where
      z.school_id=p_school and z.invoice_id=p_invoice;
  if q.payer_id<>payer or q.amount<>b.outstanding_minor or q.currency<>b.currency
    or exists(select 1 from schools_checkout_sandbox.receipts r where r.quote_id=q.id) then
    raise exception 'Invoice unavailable' using errcode='42501';
  end if;
  return query select q.id,q.amount,q.currency,q.session_id;
end $$;

create function public.sandbox_fee_bind(p_quote uuid, p_session text)
returns boolean language plpgsql security definer set search_path='' as $$
begin
  if p_session is null or p_session !~ '^cs_test_[A-Za-z0-9]+$' then
    raise exception 'Invalid test session';
  end if;
  update schools_checkout_sandbox.quotes q set session_id=p_session
   where q.id=p_quote and (q.session_id is null or q.session_id=p_session);
  if not found then raise exception 'Quote/session conflict'; end if;
  return true;
end $$;

-- Backend-only; call after verifying exact webhook bytes and reading the paid sandbox session.
create function public.sandbox_fee_reconcile(p_quote uuid,p_session text,p_event text,p_intent text,
  p_amount integer,p_currency text,p_livemode boolean)
returns text language plpgsql security definer set search_path='' as $$
declare q record; r record;
begin
  if p_livemode is distinct from false or p_session is null or p_session !~ '^cs_test_[A-Za-z0-9]+$'
   or p_event is null or p_event !~ '^evt_[A-Za-z0-9]+$'
   or p_intent is null or p_intent !~ '^pi_[A-Za-z0-9]+$' then
    raise exception 'Invalid sandbox receipt';
  end if;
  select z.* into q from schools_checkout_sandbox.quotes z where z.id=p_quote for update;
  if not found or q.session_id is distinct from p_session or q.amount is distinct from p_amount
      or q.currency is distinct from p_currency then
    raise exception 'Quote mismatch';
  end if;
  select x.* into r from schools_checkout_sandbox.receipts x where x.quote_id=p_quote;
  if found then
    if r.session_id=p_session and r.intent_id=p_intent and not exists(
      select 1 from schools_checkout_sandbox.receipts x where x.event_id=p_event and x.quote_id<>p_quote
    ) then return 'duplicate'; end if;
    raise exception 'Receipt conflict';
  end if;
  insert into schools_checkout_sandbox.receipts(quote_id,event_id,session_id,intent_id,amount,currency)
  values(p_quote,p_event,p_session,p_intent,p_amount,p_currency);
  return 'recorded';
end $$;
revoke all on function public.sandbox_fee_quote(uuid,uuid) from public,anon,authenticated,service_role;
revoke all on function public.sandbox_fee_bind(uuid,text) from public,anon,authenticated,service_role;
revoke all on function public.sandbox_fee_reconcile(uuid,text,text,text,integer,text,boolean) from public,anon,authenticated,service_role;
grant execute on function public.sandbox_fee_quote(uuid,uuid) to authenticated;
grant execute on function public.sandbox_fee_bind(uuid,text) to service_role;
grant execute on function public.sandbox_fee_reconcile(uuid,text,text,text,integer,text,boolean) to service_role;
create function public.sandbox_fee_lookup(p_quote uuid)
returns table(id uuid,amount integer,currency text,session_id text)
language sql stable security definer set search_path='' as $$
select q.id,q.amount,q.currency,q.session_id from schools_checkout_sandbox.quotes q where q.id=p_quote
$$;
revoke all on function public.sandbox_fee_lookup(uuid) from public,anon,authenticated,service_role;
grant execute on function public.sandbox_fee_lookup(uuid) to service_role;
commit;
