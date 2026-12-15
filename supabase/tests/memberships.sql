\set ON_ERROR_STOP on
begin;
insert into auth.users(id) values ('00000000-0000-0000-0000-000000000011'),('00000000-0000-0000-0000-000000000012'),('00000000-0000-0000-0000-000000000013');
insert into schools_private.platform_operators values ('00000000-0000-0000-0000-000000000011');
insert into public.schools(id,name,slug,status) values ('00000000-0000-0000-0000-000000000001','Test One','test-one','active'),('00000000-0000-0000-0000-000000000002','Test Two','test-two','active');
insert into public.school_memberships values ('00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000012','owner',true),('00000000-0000-0000-0000-000000000002','00000000-0000-0000-0000-000000000013','owner',true);
set local role anon;
do $$begin
 if has_function_privilege(current_user,'public.schools_list_plans()','EXECUTE') then raise exception 'Anonymous grant'; end if;
end$$;
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000011',true),set_config('request.jwt.claims','{"aal":"aal1"}',true);
do $$begin
 begin perform public.schools_list_plans(); raise exception 'MFA bypass'; exception when insufficient_privilege then null; end;
end$$;
select set_config('request.jwt.claims','{"aal":"aal2"}',true);
do $$
declare t uuid:='00000000-0000-0000-0000-000000000001'; a uuid; p uuid;
begin
 p:=public.schools_save_plan('Basic','monthly',12000,'GBP',array['Attendance']);
 if (select count(*) from public.schools_list_plans() where status='draft')<>1 then raise exception 'Missing draft'; end if;
 begin perform public.schools_assign_plan(t,p,current_date,current_date+30,true); raise exception 'Draft assigned'; exception when invalid_parameter_value then null; end;
 perform public.schools_save_plan('Basic','monthly',15000,'GBP',array['Attendance'],p);
 perform public.schools_set_plan_status(p,'active');
 a:=public.schools_assign_plan(t,p,current_date,current_date+30,true);
 if a<>public.schools_assign_plan(t,p,current_date,current_date+30,true) then raise exception 'Retry duplicated'; end if;
 begin perform public.schools_assign_plan(t,p,current_date+20,current_date+40,false); raise exception 'Overlap allowed'; exception when invalid_parameter_value then null; end;
 perform public.schools_assign_plan(t,p,current_date+30,current_date+60,false);
 perform public.schools_set_plan_status(p,'archived');
 begin perform public.schools_assign_plan(t,p,current_date+60,current_date+90,false); raise exception 'Archived assigned'; exception when invalid_parameter_value then null; end;
 if (select count(*) from public.schools_list_plan_assignments(t) where price_minor=15000)<>2 then raise exception 'Snapshot history lost'; end if;
 if exists(select 1 from public.school_plan_assignments) then raise exception 'Operator direct tenant visibility'; end if;
end$$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000012',true);
do $$
begin
 if (select count(*) from public.school_plan_assignments)<>2 then raise exception 'Wrong owner read'; end if;
 if (select count(*) from public.schools_current_plan('00000000-0000-0000-0000-000000000001'))<>1 then raise exception 'Current plan filter failed'; end if;
 begin perform public.schools_list_plans(); raise exception 'Owner platform authorization leak'; exception when insufficient_privilege then null; end;
 begin delete from public.school_plan_assignments; raise exception 'Owner mutation allowed'; exception when insufficient_privilege then null; end;
end$$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000013',true);
do $$begin
 if exists(select 1 from public.school_plan_assignments) then raise exception 'Cross-school plan leak'; end if;
end$$;
reset role;
do $$begin
 if (select count(*) from schools_private.subscription_plan_events)<>4 then raise exception 'Missing plan audit'; end if;
 if (select count(*) from schools_private.audit_log where action='subscription.assigned')<>2 then raise exception 'Missing assignment audit'; end if;
end$$;
rollback;
