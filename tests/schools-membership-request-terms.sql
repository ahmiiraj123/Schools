\set ON_ERROR_STOP on
begin;
-- Disposable integration fixture; wrap in BEGIN/ROLLBACK.
create or replace function schools_private.membership_today() returns date language sql stable set search_path='' as $$select date '2028-03-02'$$;
do $$ begin
 if schools_private.request_term_end('2028-01-31','monthly')<>'2028-02-29' or
    schools_private.request_term_end('2028-02-29','yearly')<>'2029-02-28' or
    schools_private.request_term_end('2028-01-31','quarterly')<>'2028-04-30' then raise exception 'Calendar billing math failed'; end if;
end $$;
insert into auth.users(id,email) values('b35f2703-ef69-4824-a432-16a552ac72da','membership-dates-synthetic-owner@example.invalid'),('b35f2703-ef69-4824-a432-16a552ac72db','membership-dates-synthetic-operator@example.invalid');
insert into schools_private.platform_operators values('b35f2703-ef69-4824-a432-16a552ac72db');
insert into public.schools(id,name,slug,status) values
('b35f2703-ef69-4824-a432-16a552ac72dc','Membership term fixture 1','membership-term-fixture-1','active'),
('b35f2703-ef69-4824-a432-16a552ac72dd','Membership term fixture 2','membership-term-fixture-2','active');
insert into public.school_memberships(school_id,user_id,role,active) values
('b35f2703-ef69-4824-a432-16a552ac72dc','b35f2703-ef69-4824-a432-16a552ac72da','owner',true),
('b35f2703-ef69-4824-a432-16a552ac72dd','b35f2703-ef69-4824-a432-16a552ac72da','owner',true);
insert into schools_private.subscription_plans(id,name,billing_interval,price_minor,currency,features,status) values
('b35f2703-ef69-4824-a432-16a552ac72de','Membership term monthly','monthly',100,'GBP',array[]::text[],'active'),
('b35f2703-ef69-4824-a432-16a552ac72df','Membership term yearly','yearly',200,'GBP',array[]::text[],'active');
insert into schools_private.plan_requests(id,school_id,plan_id,requested_by,requested_at) values
('b35f2703-ef69-4824-a432-16a552ac72e0','b35f2703-ef69-4824-a432-16a552ac72dc','b35f2703-ef69-4824-a432-16a552ac72de','b35f2703-ef69-4824-a432-16a552ac72da','2028-03-01 00:25:00+01'),
('b35f2703-ef69-4824-a432-16a552ac72e1','b35f2703-ef69-4824-a432-16a552ac72dd','b35f2703-ef69-4824-a432-16a552ac72df','b35f2703-ef69-4824-a432-16a552ac72da','2028-02-29 18:00:00+00');
insert into public.school_plan_assignments(id,school_id,plan_id,plan_name,billing_interval,price_minor,currency,features,starts_on,ends_on,trial,ended_at) values
('b35f2703-ef69-4824-a432-16a552ac72e2','b35f2703-ef69-4824-a432-16a552ac72dd','b35f2703-ef69-4824-a432-16a552ac72de','Membership term monthly','monthly',100,'GBP',array[]::text[],'2028-02-28','2028-03-28',false,'2028-02-28 21:00+00');
insert into public.school_plan_assignments(id,school_id,plan_id,plan_name,billing_interval,price_minor,currency,features,starts_on,ends_on,trial) values
('b35f2703-ef69-4824-a432-16a552ac72e3','b35f2703-ef69-4824-a432-16a552ac72dd','b35f2703-ef69-4824-a432-16a552ac72de','Membership term monthly','monthly',100,'GBP',array[]::text[],'2028-05-01','2028-05-08',false);
update schools_private.membership_enforcement set enabled=true;
set local role authenticated;
do $$
declare s1 uuid='b35f2703-ef69-4824-a432-16a552ac72dc'; s2 uuid='b35f2703-ef69-4824-a432-16a552ac72dd';
 r1 uuid='b35f2703-ef69-4824-a432-16a552ac72e0'; r2 uuid='b35f2703-ef69-4824-a432-16a552ac72e1';
 a uuid='b35f2703-ef69-4824-a432-16a552ac72e2'; monthly uuid='b35f2703-ef69-4824-a432-16a552ac72de'; x jsonb; competitor uuid='b35f2703-ef69-4824-a432-16a552ac72e3';
begin
 perform set_config('request.jwt.claims','{"sub":"b35f2703-ef69-4824-a432-16a552ac72da","role":"authenticated","aal":"aal2"}',true);
 if schools_private.has_role(s1,null) or schools_private.has_role(s2,null) then raise exception 'Pending approval granted access'; end if;
 perform set_config('request.jwt.claims','{"sub":"b35f2703-ef69-4824-a432-16a552ac72db","role":"authenticated","aal":"aal2"}',true);
 select j into x from jsonb_array_elements(public.schools_admin_membership_requests()) j where j->>'id'=r2::text;
 if x->>'starts_on' is distinct from '2028-02-29' or x->>'ends_on' is distinct from '2029-02-28' or x->>'resume_assignment' is not null then raise exception 'Preview dates or cross-month resumption mismatch'; end if;
 x:=public.schools_admin_manage_membership(s1,'approve',p_starts_on=>'2028-03-02',p_ends_on=>'2028-04-01',p_request_id=>r1);
 if x->>'starts_on' is distinct from '2028-02-29' or x->>'ends_on' is distinct from '2028-03-29' then raise exception 'Delayed approval did not anchor to UTC request date'; end if;
 begin perform public.schools_admin_manage_membership(s2,'approve_resume',p_request_id=>r2,p_assignment_id=>a);
   raise exception 'Overlapping term resumed'; exception when invalid_parameter_value then
    if sqlerrm not like '%overlap%' then raise; end if;
 end;
 if not exists(select 1 from jsonb_array_elements(public.schools_admin_membership_requests()) j where j->>'id'=r2::text) then raise exception 'Conflict mutated request'; end if;
 perform public.schools_admin_manage_membership(s2,'end',p_assignment_id=>competitor);
 select j into x from jsonb_array_elements(public.schools_admin_membership_requests()) j where j->>'id'=r2::text;
 if x->'resume_assignment'->>'id' is distinct from a::text then raise exception 'Cross-month resumption preview missing'; end if;
 x:=public.schools_admin_manage_membership(s2,'approve_resume',p_starts_on=>'2028-03-02',p_ends_on=>'2028-03-03',p_request_id=>r2,p_assignment_id=>a);
 if x->>'id' is distinct from a::text or x->>'starts_on' is distinct from '2028-02-29' or x->>'ends_on' is distinct from '2029-02-28' then raise exception 'Resume id or term mismatch'; end if;
 perform set_config('request.jwt.claims','{"sub":"b35f2703-ef69-4824-a432-16a552ac72da","role":"authenticated","aal":"aal2"}',true);
 if not schools_private.has_role(s1,null) or not schools_private.has_role(s2,null) then raise exception 'Approval did not activate access'; end if;
end $$;
reset role;

select 'request-term lifecycle passed' as result;
rollback;
