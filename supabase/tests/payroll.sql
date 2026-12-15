begin;
insert into auth.users(id) select ('00000000-0000-0000-0000-00000000001'||i)::uuid from generate_series(1,5) as i;
insert into public.schools(id,name,slug,status) values ('00000000-0000-0000-0000-000000000001','First','first','active'),('00000000-0000-0000-0000-000000000002','Second','second','active');
insert into public.school_memberships values
('00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000011','hr_manager',true),
('00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000012','accountant',true),
('00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000013','teacher',true),
('00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000014','teacher',true),
('00000000-0000-0000-0000-000000000002','00000000-0000-0000-0000-000000000015','owner',true);
insert into public.school_staff_directory(school_id,user_id,staff_role,display_name) values
('00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000013','teacher','First Employee'),
('00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000014','teacher','Second Employee');
set local role anon;
do $$begin
 if has_table_privilege(current_user,'public.school_payroll_lines','SELECT') then raise exception 'Anonymous payroll read'; end if;
end$$;
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000011',true),set_config('test.tenant','00000000-0000-0000-0000-000000000001',true);
do $$
declare t uuid:=current_setting('test.tenant')::uuid; r uuid;
begin
 r:=public.schools_open_payroll(t,'2099-01-01','2099-01-31','GBP');
 perform set_config('test.payroll',r::text,true);
 if r<>public.schools_open_payroll(t,'2099-01-01','2099-01-31','GBP') then raise exception 'Retry duplicate'; end if;
 begin perform public.schools_open_payroll(t,'2099-01-31','2099-02-01','GBP'); raise exception 'Overlapping period'; exception when invalid_parameter_value then null; end;
 if (select count(*) from public.schools_payroll_staff_options(t,'First'))<>1 then raise exception 'Unexpected directory search result'; end if;
 perform public.schools_save_payroll_line(t,r,'00000000-0000-0000-0000-000000000013',10000,2000);
 perform public.schools_save_payroll_line(t,r,'00000000-0000-0000-0000-000000000014',15000,3000);
 begin perform public.schools_save_payroll_line(t,r,'00000000-0000-0000-0000-000000000015',15000,3000); raise exception 'Cross-school employee assigned'; exception when invalid_parameter_value then null; end;
 begin perform public.schools_approve_payroll(t,r); raise exception 'HR approved'; exception when insufficient_privilege then null; end;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000013',true);
do $$begin if exists(select 1 from public.school_payroll_runs) or exists(select 1 from public.school_payroll_lines) then raise exception 'Staff draft leak'; end if; end$$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000012',true);
do $$
declare t uuid:=current_setting('test.tenant')::uuid;r uuid:=current_setting('test.payroll')::uuid;
begin
 perform public.schools_approve_payroll(t,r);
 perform public.schools_approve_payroll(t,r);
 begin perform public.schools_save_payroll_line(t,r,'00000000-0000-0000-0000-000000000013',11000,2000); raise exception 'Approved run changed'; exception when invalid_parameter_value then null; end;
 begin delete from public.school_payroll_lines; raise exception 'Direct delete allowed'; exception when insufficient_privilege then null; end;
end$$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000013',true);
do $$begin
 if (select count(*) from public.school_payroll_runs)<>1 or (select count(*) from public.school_payroll_lines)<>1
 or (select net_minor from public.school_payroll_lines)<>8000 then raise exception 'Wrong approved payslip scope'; end if;
end$$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000015',true);
do $$begin
 if exists(select 1 from public.school_payroll_runs) or exists(select 1 from public.school_payroll_lines) then raise exception 'Cross-school payroll leak'; end if;
end$$;
reset role;
do $$begin if (select count(*) from schools_private.audit_log where action='payroll.approved')<>1 then raise exception 'Incorrect approval audit'; end if; end$$;
rollback;