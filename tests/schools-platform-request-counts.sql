\set ON_ERROR_STOP on
begin;
insert into auth.users(id,email) values ('ab7e17df-5246-42a6-b1f4-ba5f474d1730','request-badge-synthetic-ops@example.invalid'),('ab7e17df-5246-42a6-b1f4-ba5f474d1731','request-badge-synthetic-owner@example.invalid');
insert into schools_private.platform_operators(user_id) values('ab7e17df-5246-42a6-b1f4-ba5f474d1730');
insert into public.schools(id,name,slug,status) values('ab7e17df-5246-42a6-b1f4-ba5f474d1732','Badge fixture','badge-private-fixture','active');
insert into public.school_memberships(school_id,user_id,role,active) values('ab7e17df-5246-42a6-b1f4-ba5f474d1732','ab7e17df-5246-42a6-b1f4-ba5f474d1731','owner',true);
insert into schools_private.subscription_plans(id,name,billing_interval,price_minor,currency,features,status) values('ab7e17df-5246-42a6-b1f4-ba5f474d1733','Badge fixture','monthly',100,'GBP',array[]::text[],'active');
set local role authenticated;
do $$
declare before_count bigint; counters jsonb; r uuid;
begin
 perform set_config('request.jwt.claims','{"sub":"ab7e17df-5246-42a6-b1f4-ba5f474d1730","role":"authenticated","aal":"aal1"}',true);
 begin perform public.schools_admin_request_counts(); raise exception 'MFA bypass'; exception when insufficient_privilege then null; end;
 perform set_config('request.jwt.claims','{"sub":"ab7e17df-5246-42a6-b1f4-ba5f474d1730","role":"authenticated","aal":"aal2"}',true);
 before_count:=(public.schools_admin_request_counts()->>'total')::bigint;
 perform set_config('request.jwt.claims','{"sub":"ab7e17df-5246-42a6-b1f4-ba5f474d1731","role":"authenticated","aal":"aal2"}',true);
 begin perform public.schools_admin_request_counts(); raise exception 'Owner saw platform badge count'; exception when insufficient_privilege then null; end;
 r:=(public.schools_request_membership('ab7e17df-5246-42a6-b1f4-ba5f474d1732','ab7e17df-5246-42a6-b1f4-ba5f474d1733')->>'id')::uuid;
 perform set_config('request.jwt.claims','{"sub":"ab7e17df-5246-42a6-b1f4-ba5f474d1730","role":"authenticated","aal":"aal2"}',true);
 counters:=public.schools_admin_request_counts();
 if (counters->>'total')::bigint is distinct from before_count+1 or (counters->>'membership')::bigint is distinct from before_count+1 then raise exception 'Badge did not count new request'; end if;
 perform public.schools_admin_manage_membership('ab7e17df-5246-42a6-b1f4-ba5f474d1732','reject',p_request_id=>r);
 if (public.schools_admin_request_counts()->>'total')::bigint is distinct from before_count then raise exception 'Badge did not clear rejected request'; end if;
end $$;
reset role;
select 'platform request badge passed' as result;
rollback;
