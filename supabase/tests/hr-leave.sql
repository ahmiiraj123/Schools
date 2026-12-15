\set ON_ERROR_STOP on
begin;
insert into auth.users(id) values ('10000000-0000-0000-0000-000000000011'),('10000000-0000-0000-0000-000000000012'),('10000000-0000-0000-0000-000000000013'),('10000000-0000-0000-0000-000000000014');
insert into public.schools(id,name,slug,status) values ('10000000-0000-0000-0000-000000000001','A','hr-a','active'),('10000000-0000-0000-0000-000000000002','B','hr-b','active');
insert into public.school_memberships values ('10000000-0000-0000-0000-000000000001','10000000-0000-0000-0000-000000000011','hr_manager',true),('10000000-0000-0000-0000-000000000001','10000000-0000-0000-0000-000000000012','teacher',true),('10000000-0000-0000-0000-000000000002','10000000-0000-0000-0000-000000000013','owner',true),('10000000-0000-0000-0000-000000000001','10000000-0000-0000-0000-000000000014','parent',true);
set local role authenticated;
select set_config('request.jwt.claim.sub','10000000-0000-0000-0000-000000000011',true);
insert into public.school_staff_directory(school_id,user_id,staff_role,display_name) values ('10000000-0000-0000-0000-000000000001','10000000-0000-0000-0000-000000000011','hr_manager','HR Test'),('10000000-0000-0000-0000-000000000001','10000000-0000-0000-0000-000000000012','teacher','Teacher Test');
insert into public.school_leave_requests(school_id,starts_on,ends_on,category) values ('10000000-0000-0000-0000-000000000001','2099-01-01','2099-01-02','personal');
do $$ begin
 begin insert into public.school_leave_decisions(school_id,request_id,decision) select school_id,id,'approved' from public.school_leave_requests; raise exception 'Own leave approved'; exception when insufficient_privilege then null; end;
 begin insert into public.school_staff_directory(school_id,user_id,staff_role,display_name) values ('10000000-0000-0000-0000-000000000001','10000000-0000-0000-0000-000000000013','owner','Cross-school'); raise exception 'Cross-school staff inserted'; exception when foreign_key_violation then null; end;
end $$;
select set_config('request.jwt.claim.sub','10000000-0000-0000-0000-000000000012',true);
do $$ begin
 if (select count(*) from public.school_staff_directory)<>1 or exists(select 1 from public.school_leave_requests) then raise exception 'Employee reads others'; end if;
end $$;
insert into public.school_leave_requests(school_id,starts_on,ends_on,category) values ('10000000-0000-0000-0000-000000000001','2099-01-02','2099-01-03','annual');
do $$ begin
 begin insert into public.school_leave_decisions(school_id,request_id,decision) select school_id,id,'approved' from public.school_leave_requests; raise exception 'Employee approved'; exception when insufficient_privilege then null; end;
end $$;
select set_config('request.jwt.claim.sub','10000000-0000-0000-0000-000000000011',true);
insert into public.school_leave_decisions(school_id,request_id,decision) select school_id,id,'approved' from public.school_leave_requests where employee_id <> auth.uid();
do $$ begin
 begin insert into public.school_leave_decisions(school_id,request_id,decision) select school_id,id,'rejected' from public.school_leave_requests where employee_id <> auth.uid(); raise exception 'Duplicate approval'; exception when unique_violation then null; end;
end $$;
select set_config('request.jwt.claim.sub','10000000-0000-0000-0000-000000000012',true);
do $$ begin if (select decision from public.school_leave_decisions) is distinct from 'approved' then raise exception 'Employee cannot see approval'; end if; end $$;
select set_config('request.jwt.claim.sub','10000000-0000-0000-0000-000000000013',true);
do $$ begin if exists(select 1 from public.school_staff_directory) or exists(select 1 from public.school_leave_requests) or exists(select 1 from public.school_leave_decisions) then raise exception 'Cross-school leak'; end if; end $$;
select set_config('request.jwt.claim.sub','10000000-0000-0000-0000-000000000014',true);
do $$ begin if exists(select 1 from public.school_staff_directory) or exists(select 1 from public.school_leave_requests) or exists(select 1 from public.school_leave_decisions) then raise exception 'Parent HR leak'; end if; end $$;
set local role anon;
do $$ begin if has_table_privilege(current_user,'public.school_leave_requests','SELECT') then raise exception 'Anonymous read'; end if; end $$;
reset role;
set local role authenticated;
select set_config('request.jwt.claim.sub','10000000-0000-0000-0000-000000000011',true);
update public.school_staff_directory set department='Synthetic department' where user_id='10000000-0000-0000-0000-000000000012';
reset role;
do $$ begin if (select count(*) from schools_private.staff_directory_edit_audit where acted_by='10000000-0000-0000-0000-000000000011')<>1 then raise exception 'Edit audit missing'; end if; end $$;
rollback;