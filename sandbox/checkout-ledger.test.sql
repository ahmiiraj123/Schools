\set ON_ERROR_STOP on
create role anon;
create role authenticated;
create role service_role;
create schema auth;
create schema schools_private;
create type public.school_role as enum ('parent','owner');
create function auth.uid() returns uuid language sql stable as
$$select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid$$;
create table schools_private.memberships(school_id uuid, user_id uuid, role public.school_role, active bool);
create function schools_private.has_role(p_school uuid,p_roles public.school_role[]) returns boolean
language sql stable as $$select exists(select 1 from schools_private.memberships where school_id=p_school and user_id=auth.uid() and active and role=any(p_roles))$$;
create table schools_private.guardians(school_id uuid,student_id uuid,guardian_user_id uuid);
create table public.school_fee_balances(school_id uuid,id uuid,student_id uuid,outstanding_minor bigint,currency text);
insert into public.school_fee_balances values
 ('10000000-0000-0000-0000-000000000001','20000000-0000-0000-0000-000000000001','30000000-0000-0000-0000-000000000001',1250,'GBP'),
 ('10000000-0000-0000-0000-000000000002','20000000-0000-0000-0000-000000000001','30000000-0000-0000-0000-000000000001',6750,'GBP');
insert into schools_private.memberships values
 ('10000000-0000-0000-0000-000000000001','40000000-0000-0000-0000-000000000001','parent',true),
 ('10000000-0000-0000-0000-000000000002','40000000-0000-0000-0000-000000000001','parent',true),
 ('10000000-0000-0000-0000-000000000001','40000000-0000-0000-0000-000000000002','parent',false);
insert into schools_private.guardians values
 ('10000000-0000-0000-0000-000000000001','30000000-0000-0000-0000-000000000001','40000000-0000-0000-0000-000000000001'),
 ('10000000-0000-0000-0000-000000000001','30000000-0000-0000-0000-000000000001','40000000-0000-0000-0000-000000000002');

\ir checkout-ledger.sql

begin;
set local role authenticated;
select set_config('request.jwt.claim.sub','40000000-0000-0000-0000-000000000001',true);
do $$
declare q record; q2 record;
begin
 select * into strict q from public.sandbox_fee_quote('10000000-0000-0000-0000-000000000001','20000000-0000-0000-0000-000000000001');
 select * into strict q2 from public.sandbox_fee_quote('10000000-0000-0000-0000-000000000001','20000000-0000-0000-0000-000000000001');
 if q.amount is distinct from 1250 or q.currency is distinct from 'gbp' or q.quote_id is distinct from q2.quote_id then
   raise exception 'Untrusted quote or duplicate'; end if;
 perform set_config('test.quote', q.quote_id::text,true);
 begin
 perform public.sandbox_fee_quote('10000000-0000-0000-0000-000000000002','20000000-0000-0000-0000-000000000001');
 raise exception 'Cross-tenant quote'; exception when insufficient_privilege then null; end;
 begin
 perform public.sandbox_fee_bind(q.quote_id,'cs_test_Example');
 raise exception 'Unexpected caller privilege'; exception when insufficient_privilege then null; end;
 begin
 perform public.sandbox_fee_lookup(q.quote_id);
 raise exception 'Backend quote lookup exposed'; exception when insufficient_privilege then null; end;
 perform set_config('request.jwt.claim.sub','40000000-0000-0000-0000-000000000002',true);
 begin
 perform public.sandbox_fee_quote('10000000-0000-0000-0000-000000000001','20000000-0000-0000-0000-000000000001');
 raise exception 'Inactive guardian'; exception when insufficient_privilege then null; end;
end $$;
set local role service_role;
do $$
declare q uuid := current_setting('test.quote')::uuid; error text;
begin
 perform public.sandbox_fee_bind(q,'cs_test_Example');
 if not exists(select 1 from public.sandbox_fee_lookup(q) as stored
   where stored.id=q and stored.amount=1250 and stored.session_id='cs_test_Example')
 then raise exception 'Backend quote lookup not mapped'; end if;
 begin
 perform public.sandbox_fee_reconcile(q,'cs_test_Example','evt_A','pi_A',1500,'gbp',false);
 exception when raise_exception then get stacked diagnostics error=message_text; end;
 if error is distinct from 'Quote mismatch' then raise exception 'Accepted wrong amount'; end if;
 error:=null;
 begin
 perform public.sandbox_fee_reconcile(q,'cs_test_Example','evt_A','pi_A',1250,'gbp',true);
 exception when raise_exception then get stacked diagnostics error=message_text; end;
 if error is distinct from 'Invalid sandbox receipt' then raise exception 'Accepted live event'; end if;
 if public.sandbox_fee_reconcile(q,'cs_test_Example','evt_A','pi_A',1250,'gbp',false) <> 'recorded' then raise exception 'Did not record'; end if;
 if public.sandbox_fee_reconcile(q,'cs_test_Example','evt_A','pi_A',1250,'gbp',false) <> 'duplicate' then raise exception 'Replay was not idempotent'; end if;
 if public.sandbox_fee_reconcile(q,'cs_test_Example','evt_B','pi_A',1250,'gbp',false) <> 'duplicate' then raise exception 'Semantic replay was not idempotent'; end if;
end $$;
reset role;
do $$begin
 if (select count(*) from schools_checkout_sandbox.receipts)<>1 or
    (select sum(outstanding_minor) from public.school_fee_balances)<>8000 then raise exception 'Ledger isolation failed'; end if;
end $$;
rollback;
