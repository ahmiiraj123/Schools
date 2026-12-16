\set ON_ERROR_STOP on
begin;
insert into auth.users(id,email,email_confirmed_at,deleted_at,banned_until) values
 ('4e2cd36c-12aa-4e75-ac14-2dc9a9ab0701','operator@example.test',now(),null,null),
 ('4e2cd36c-12aa-4e75-ac14-2dc9a9ab0702','new.owner@example.test',now(),null,null),
 ('4e2cd36c-12aa-4e75-ac14-2dc9a9ab0703','current.owner@example.test',now(),null,null),
 ('4e2cd36c-12aa-4e75-ac14-2dc9a9ab0704','confirmed.staff@example.test',now(),null,null),
 ('4e2cd36c-12aa-4e75-ac14-2dc9a9ab0705','family@example.test',now(),null,null),
 ('4e2cd36c-12aa-4e75-ac14-2dc9a9ab0706','unconfirmed@example.test',null,null,null),
 ('4e2cd36c-12aa-4e75-ac14-2dc9a9ab0707','banned@example.test',now(),null,now()+interval '1 day'),
 ('4e2cd36c-12aa-4e75-ac14-2dc9a9ab0708','deleted@example.test',now(),now(),null),
 ('4e2cd36c-12aa-4e75-ac14-2dc9a9ab0709','other.staff@example.test',now(),null,null),
 ('4e2cd36c-12aa-4e75-ac14-2dc9a9ab0710','ambiguous@example.test',now(),null,null),
 ('4e2cd36c-12aa-4e75-ac14-2dc9a9ab0711','Ambiguous@example.test',now(),null,null);
insert into schools_private.platform_operators values ('4e2cd36c-12aa-4e75-ac14-2dc9a9ab0701');
insert into public.schools(id,name,slug,status) values
 ('01100000-0000-0000-0000-000000000001','Synthetic first owner','synthetic-first-owner','active'),
 ('01100000-0000-0000-0000-000000000002','Synthetic existing owner','synthetic-existing-owner','active'),
 ('01100000-0000-0000-0000-000000000003','Synthetic suspended','synthetic-suspended','suspended');
insert into public.school_memberships values
 ('01100000-0000-0000-0000-000000000001','4e2cd36c-12aa-4e75-ac14-2dc9a9ab0703','owner',false),
 ('01100000-0000-0000-0000-000000000001','4e2cd36c-12aa-4e75-ac14-2dc9a9ab0704','teacher',false),
 ('01100000-0000-0000-0000-000000000001','4e2cd36c-12aa-4e75-ac14-2dc9a9ab0704','librarian',true),
 ('01100000-0000-0000-0000-000000000001','4e2cd36c-12aa-4e75-ac14-2dc9a9ab0705','student',true),
 ('01100000-0000-0000-0000-000000000001','4e2cd36c-12aa-4e75-ac14-2dc9a9ab0705','parent',true),
 ('01100000-0000-0000-0000-000000000001','4e2cd36c-12aa-4e75-ac14-2dc9a9ab0706','receptionist',false),
 ('01100000-0000-0000-0000-000000000002','4e2cd36c-12aa-4e75-ac14-2dc9a9ab0703','owner',true),
 ('01100000-0000-0000-0000-000000000002','4e2cd36c-12aa-4e75-ac14-2dc9a9ab0709','accountant',true);
set local role anon;
do $$ begin
 begin perform public.schools_platform_list_staff_memberships('01100000-0000-0000-0000-000000000001'); raise exception 'Anonymous list succeeded'; exception when insufficient_privilege then null; end;
end $$;
set local role authenticated;
select set_config('request.jwt.claim.sub','4e2cd36c-12aa-4e75-ac14-2dc9a9ab0701',true),set_config('request.jwt.claims','{"aal":"aal1"}',true);
do $$ begin
 begin perform public.schools_platform_assign_first_owner('01100000-0000-0000-0000-000000000001','new.owner@example.test'); raise exception 'AAL1 owner write succeeded'; exception when insufficient_privilege then null; end;
 begin perform public.schools_platform_list_staff_memberships('01100000-0000-0000-0000-000000000001'); raise exception 'AAL1 list succeeded'; exception when insufficient_privilege then null; end;
 begin perform public.schools_platform_set_staff_membership('01100000-0000-0000-0000-000000000001','4e2cd36c-12aa-4e75-ac14-2dc9a9ab0704','teacher',true); raise exception 'AAL1 staff write succeeded'; exception when insufficient_privilege then null; end;
end $$;
select set_config('request.jwt.claim.sub','4e2cd36c-12aa-4e75-ac14-2dc9a9ab0703',true),set_config('request.jwt.claims','{"aal":"aal2"}',true);
do $$begin
 begin perform public.schools_platform_list_staff_memberships('01100000-0000-0000-0000-000000000002'); raise exception 'Normal owner used platform list'; exception when insufficient_privilege then null; end;
end $$;
select set_config('request.jwt.claim.sub','4e2cd36c-12aa-4e75-ac14-2dc9a9ab0701',true);
do $$
declare
 t uuid:='01100000-0000-0000-0000-000000000001'; other uuid:='01100000-0000-0000-0000-000000000002'; suspended uuid:='01100000-0000-0000-0000-000000000003';
 teacher uuid:='4e2cd36c-12aa-4e75-ac14-2dc9a9ab0704'; ow uuid:='4e2cd36c-12aa-4e75-ac14-2dc9a9ab0702'; email_addr text; r jsonb;
begin
 foreach email_addr in array array['owner@example.test','unconfirmed@example.test','banned@example.test','deleted@example.test','ambiguous@example.test'] loop
  begin perform public.schools_platform_assign_first_owner(t,email_addr); raise exception 'Ineligible address succeeded: %',email_addr; exception when no_data_found then null; end;
 end loop;
 begin perform public.schools_platform_assign_first_owner(other,'new.owner@example.test'); raise exception 'Last owner replaced'; exception when check_violation then null; end;
 begin perform public.schools_platform_assign_first_owner(suspended,'new.owner@example.test'); raise exception 'Suspended assignment succeeded'; exception when insufficient_privilege then null; end;
 r:=public.schools_platform_assign_first_owner(t,' New.Owner@EXAMPLE.TEST ');
 if r->>'school_id'<>t::text or r->>'user_id'<>ow::text or r->>'role'<>'owner' or not(r->>'active')::boolean then raise exception 'Wrong first owner result'; end if;
 begin perform public.schools_platform_assign_first_owner(t,'current.owner@example.test'); raise exception 'Duplicate active owner succeeded'; exception when check_violation then null; end;
 if (select row(user_id,role,active) from public.schools_platform_list_staff_memberships(t,1,0))
    is distinct from row(ow,'owner'::public.school_role,true) then raise exception 'Active owner not first'; end if;
 if (select count(*) from public.schools_platform_list_staff_memberships(t))<>5 or
  exists(select from public.schools_platform_list_staff_memberships(t) where role in ('student','parent') or email='other.staff@example.test') then
  raise exception 'Platform list leaked family or other-school membership';
 end if;
 begin perform public.schools_platform_list_staff_memberships(t,52,0); raise exception 'Excessive page accepted'; exception when invalid_parameter_value then null; end;
 begin perform public.schools_platform_set_staff_membership(t,ow,'owner',false); raise exception 'Active owner could be removed'; exception when insufficient_privilege then null; end;
 begin perform public.schools_platform_set_staff_membership(t,'4e2cd36c-12aa-4e75-ac14-2dc9a9ab0705','parent',false); raise exception 'Family mutability leaked'; exception when insufficient_privilege then null; end;
 begin perform public.schools_platform_set_staff_membership(other,teacher,'teacher',true); raise exception 'Cross-school change succeeded'; exception when no_data_found then null; end;
 begin perform public.schools_platform_set_staff_membership(t,'4e2cd36c-12aa-4e75-ac14-2dc9a9ab0706','receptionist',true); raise exception 'Unconfirmed staff gained access'; exception when insufficient_privilege then null; end;
 r:=public.schools_platform_set_staff_membership(t,teacher,'teacher',true);
 if r->>'user_id'<>teacher::text or not(r->>'active')::boolean then raise exception 'Staff activation not confirmed'; end if;
 perform public.schools_platform_set_staff_membership(t,teacher,'teacher',true);
 r:=public.schools_platform_set_staff_membership(t,teacher,'teacher',false);
 if (r->>'active')::boolean or not exists(select from public.schools_platform_list_staff_memberships(t) where user_id=teacher and role='teacher' and not active) then raise exception 'Staff deactivation not confirmed'; end if;
 if not exists(select from public.schools_platform_list_staff_memberships(t) where user_id=teacher and role='librarian' and active) then raise exception 'Unrelated role changed on same account'; end if;
 begin update schools_private.audit_log set action='fake' where school_id=t; raise exception 'Audit mutable by operator'; exception when insufficient_privilege then null; end;
 begin delete from schools_private.audit_log where school_id=t; raise exception 'Audit removable by operator'; exception when insufficient_privilege then null; end;
end $$;
reset role;
do $$
begin
 if (select array_agg(action order by id) from schools_private.audit_log where school_id='01100000-0000-0000-0000-000000000001')
   is distinct from array['platform.owner.assign_first','platform.membership.teacher.activate','platform.membership.teacher.deactivate'] then
  raise exception 'Expected one audit row per real change only';
 end if;
end $$;
rollback;
