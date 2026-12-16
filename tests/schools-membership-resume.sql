\set ON_ERROR_STOP on
begin;
-- Disposable integration fixture; wrap in BEGIN/ROLLBACK.
insert into auth.users(id,email) values('9d455025-7f90-401d-b1f0-f10207f79f91','school-membership-synthetic-owner@example.invalid'),('9d455025-7f90-401d-b1f0-f10207f79f92','school-membership-synthetic-operator@example.invalid');
insert into schools_private.platform_operators values('9d455025-7f90-401d-b1f0-f10207f79f92');
insert into public.schools(id,name,slug,status) values('9d455025-7f90-401d-b1f0-f10207f79f93','Membership synthetic fixture','membership-synthetic-fixture','active');
insert into public.school_memberships(school_id,user_id,role,active) values('9d455025-7f90-401d-b1f0-f10207f79f93','9d455025-7f90-401d-b1f0-f10207f79f91','owner',true);
insert into public.school_memberships(school_id,user_id,role,active) values('9d455025-7f90-401d-b1f0-f10207f79f93','9d455025-7f90-401d-b1f0-f10207f79f91','administrator',true);
insert into schools_private.subscription_plans(id,name,billing_interval,price_minor,currency,features,status) values
('9d455025-7f90-401d-b1f0-f10207f79f94','Synthetic basic','monthly',100,'GBP',array[]::text[],'active'),('9d455025-7f90-401d-b1f0-f10207f79f95','Synthetic essential','monthly',200,'GBP',array[]::text[],'active');
update schools_private.membership_enforcement set enabled=true;
set local role authenticated;
do $$
declare s uuid='9d455025-7f90-401d-b1f0-f10207f79f93'; b uuid='9d455025-7f90-401d-b1f0-f10207f79f94'; e uuid='9d455025-7f90-401d-b1f0-f10207f79f95'; r uuid; a uuid; renewed uuid; d date=(now() at time zone 'UTC')::date;
begin
 perform set_config('request.jwt.claims','{"sub":"9d455025-7f90-401d-b1f0-f10207f79f91","role":"authenticated","aal":"aal2"}',true);
 if schools_private.has_role(s,null) or jsonb_array_length(public.schools_membership_gate()) <> 1 or (public.schools_membership_gate()->0->>'role') is distinct from 'owner' or (public.schools_membership_gate()->0->>'state') is distinct from 'none' then raise exception 'Unapproved access not blocked'; end if;
 r:=(public.schools_request_membership(s,b)->>'id')::uuid;
 if (public.schools_membership_gate()->0->>'state') is distinct from 'pending' or schools_private.has_role(s,null) then raise exception 'Pending access not blocked'; end if;
 begin perform public.schools_admin_manage_membership(s,'approve',p_request_id=>r); raise exception 'Owner approved their own request'; exception when insufficient_privilege then null; end;
 perform set_config('request.jwt.claims','{"sub":"9d455025-7f90-401d-b1f0-f10207f79f92","role":"authenticated","aal":"aal1"}',true);
 begin perform public.schools_admin_manage_membership(s,'approve',p_request_id=>r); raise exception 'Operator did not require MFA'; exception when insufficient_privilege then null; end;
 perform set_config('request.jwt.claims','{"sub":"9d455025-7f90-401d-b1f0-f10207f79f92","role":"authenticated","aal":"aal2"}',true);
 if not exists(select 1 from jsonb_array_elements(public.schools_admin_membership_requests()) x where x->>'id'=r::text) then raise exception 'Request not listed'; end if;
 a:=(public.schools_admin_manage_membership(s,'approve',p_request_id=>r,p_starts_on=>d,p_ends_on=>d+30)->>'id')::uuid;
 begin perform public.schools_assign_plan(s,e,d,d+2,false); raise exception 'Overlap allowed'; exception when invalid_parameter_value then null; end;
 if (public.schools_admin_manage_membership(s,'upgrade',p_plan_id=>e,p_assignment_id=>a)->>'id')::uuid is distinct from a then raise exception 'Upgrade started second assignment'; end if;
 perform set_config('request.jwt.claims','{"sub":"9d455025-7f90-401d-b1f0-f10207f79f91","role":"authenticated","aal":"aal2"}',true);
 if not schools_private.has_role(s,null) or (public.schools_membership_gate()->0->'assignment'->>'plan_id')::uuid is distinct from e then raise exception 'Approved upgrade failed'; end if;
 perform set_config('request.jwt.claims','{"sub":"9d455025-7f90-401d-b1f0-f10207f79f92","role":"authenticated","aal":"aal2"}',true);
 perform public.schools_admin_manage_membership(s,'edit_dates',p_starts_on=>d,p_ends_on=>d+31,p_assignment_id=>a);
 perform public.schools_admin_manage_membership(s,'end',p_assignment_id=>a);
 begin perform public.schools_admin_manage_membership(s,'assign',p_plan_id=>b,p_starts_on=>d,p_ends_on=>d+2); raise exception 'Second activation allowed after ending in the same calendar month'; exception when invalid_parameter_value then null; end;
 perform set_config('request.jwt.claims','{"sub":"9d455025-7f90-401d-b1f0-f10207f79f91","role":"authenticated","aal":"aal2"}',true);
 if schools_private.has_role(s,null) or (public.schools_membership_gate()->0->>'state') is distinct from 'ended' then raise exception 'Ended membership still granted access'; end if;
 r:=(public.schools_request_membership(s,b)->>'id')::uuid;
 perform set_config('request.jwt.claims','{"sub":"9d455025-7f90-401d-b1f0-f10207f79f92","role":"authenticated","aal":"aal2"}',true);
 begin perform public.schools_admin_manage_membership(s,'approve',p_request_id=>r); raise exception 'Ordinary approval started a second membership'; exception when invalid_parameter_value then null; end;
 if (public.schools_admin_manage_membership(s,'approve_resume',p_request_id=>r,p_assignment_id=>a)->>'id')::uuid is distinct from a
 then raise exception 'Resumption changed identity'; end if;
 if exists(select 1 from jsonb_array_elements(public.schools_admin_membership_requests()) x where x->>'id'=r::text)
 then raise exception 'Resumption did not approve request atomically'; end if;
 perform set_config('request.jwt.claims','{"sub":"9d455025-7f90-401d-b1f0-f10207f79f91","role":"authenticated","aal":"aal2"}',true);
 if not schools_private.has_role(s,null)
   or (public.schools_membership_gate()->0->'assignment'->>'starts_on')::date is distinct from d
   or (public.schools_membership_gate()->0->'assignment'->>'ends_on')::date is distinct from d+31
 then raise exception 'Resumption changed dates or access'; end if;
 perform set_config('request.jwt.claims','{"sub":"9d455025-7f90-401d-b1f0-f10207f79f92","role":"authenticated","aal":"aal2"}',true);
 renewed:=(public.schools_admin_manage_membership(s,'assign',p_plan_id=>b,p_starts_on=>d+62,p_ends_on=>d+65)->>'id')::uuid;
 perform public.schools_admin_manage_membership(s,'end',p_assignment_id=>renewed);
 begin perform public.schools_admin_manage_membership(s,'resume',p_assignment_id=>renewed); raise exception 'Never-started membership resumed'; exception when invalid_parameter_value then null; end;
 perform public.schools_admin_manage_membership(s,'assign',p_plan_id=>e,p_starts_on=>d+62,p_ends_on=>d+65);
end $$;
reset role;

select 'resume lifecycle passed' as result;
rollback;
