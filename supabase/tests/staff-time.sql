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
do $$begin if has_table_privilege(current_user,'public.school_staff_time_entries','SELECT') then raise exception 'Anonymous time read'; end if; end$$;
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000013',true),set_config('test.tenant','00000000-0000-0000-0000-000000000001',true);
do $$
declare t uuid:=current_setting('test.tenant')::uuid; i uuid:=gen_random_uuid(); o uuid:=gen_random_uuid(); e uuid; n uuid;
begin
 e:=public.schools_staff_clock_in(t,i);
 if e<>public.schools_staff_clock_in(t,i) then raise exception 'Clock in retry repeated'; end if;
 perform set_config('test.first',e::text,true);
 begin perform public.schools_staff_clock_in(t,gen_random_uuid());raise exception 'Duplicate active shift';exception when invalid_parameter_value then null;end;
 if e<>public.schools_staff_clock_out(t,e,o) or e<>public.schools_staff_clock_out(t,e,o) then raise exception 'Clock out retry repeated'; end if;
 n:=public.schools_staff_clock_in(t,gen_random_uuid());
 begin perform public.schools_staff_clock_out(t,n,o);raise exception 'Old retry closed current shift';exception when invalid_parameter_value then null;end;
 if not exists(select 1 from public.school_staff_time_entries where id=n and clocked_out_at is null) then raise exception 'Current shift was closed'; end if;
 if not exists(select 1 from public.school_staff_time_entries where id=e and clocked_out_at>=clocked_in_at) then raise exception 'Invalid timestamps'; end if;
 begin delete from public.school_staff_time_entries;raise exception 'Time records can be deleted';exception when insufficient_privilege then null;end;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000014',true);
do $$begin
 if exists(select 1 from public.school_staff_time_entries) then raise exception 'Colleague time leak'; end if;
 begin perform public.schools_staff_clock_out(current_setting('test.tenant')::uuid,current_setting('test.first')::uuid,gen_random_uuid());raise exception 'Colleague altered entry';exception when invalid_parameter_value then null;end;
end$$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000011',true);
do $$begin
 if (select count(*) from public.school_staff_time_entries)<>2 then raise exception 'HR roster missing'; end if;
 begin perform public.schools_staff_clock_in(current_setting('test.tenant')::uuid,gen_random_uuid());raise exception 'Unregistered staff clocked in';exception when insufficient_privilege then null;end;
end$$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000015',true);
do $$begin if exists(select 1 from public.school_staff_time_entries) then raise exception 'Cross-school roster leak'; end if; end$$;
reset role;
do $$begin if (select count(*) from schools_private.audit_log where action like 'staff_time.%')<>3 then raise exception 'Wrong audit count'; end if; end$$;
rollback;
