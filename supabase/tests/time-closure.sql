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


insert into public.school_staff_time_entries(school_id,id,employee_id,employee_name,clocked_in_at,clock_in_request_id)
values ('00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000013','Synthetic Former Staff','2000-01-01 09:00Z',gen_random_uuid()),
('00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000002','00000000-0000-0000-0000-000000000011','Synthetic HR','2000-01-01 09:00Z',gen_random_uuid());
update public.school_memberships set active=false where user_id='00000000-0000-0000-0000-000000000013';
set local role authenticated;
select set_config('test.t','00000000-0000-0000-0000-000000000001',true);
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000015',true);
do $$begin
 begin perform public.schools_hr_close_staff_time(current_setting('test.t')::uuid,current_setting('test.t')::uuid,'2000-01-01 17:00Z','Verified externally');raise exception 'Cross-school closure';exception when insufficient_privilege then null;end;
end$$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000011',true);
do $$declare t uuid:=current_setting('test.t')::uuid; e uuid:=t;
begin
 begin perform public.schools_hr_close_staff_time(t,e,'2000-01-01 08:00Z','Verified externally');raise exception 'Early time accepted';exception when invalid_parameter_value then null;end;
 begin perform public.schools_hr_close_staff_time(t,'00000000-0000-0000-0000-000000000002','2000-01-01 17:00Z','Verified externally');raise exception 'Self adjustment';exception when insufficient_privilege then null;end;
 perform public.schools_hr_close_staff_time(t,e,'2000-01-01 17:00Z','Verified externally');
 perform public.schools_hr_close_staff_time(t,e,'2000-01-01 17:00Z','Verified externally');
 begin perform public.schools_hr_close_staff_time(t,e,'2000-01-01 18:00Z','Changed time');raise exception 'Closed shift edited';exception when invalid_parameter_value then null;end;
 if not exists(select 1 from public.school_staff_time_entries where id=e and clocked_out_at='2000-01-01 17:00Z') then raise exception 'Incorrect closure time'; end if;
end$$;
reset role;
do $$begin
 if (select count(*) from schools_private.staff_time_closures where reason='Verified externally')<>1 or
 (select count(*) from schools_private.audit_log where action='staff_time.manager_closed')<>1 then raise exception 'Wrong audit history'; end if;
end$$;
rollback;
