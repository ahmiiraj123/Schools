\set ON_ERROR_STOP on
begin;
insert into auth.users(id) values ('00000000-0000-0000-0000-000000000011'),('00000000-0000-0000-0000-000000000012'),('00000000-0000-0000-0000-000000000013'),('00000000-0000-0000-0000-000000000014'),('00000000-0000-0000-0000-000000000015');
insert into public.schools(id,name,slug,status) values ('00000000-0000-0000-0000-000000000001','Synthetic A','synthetic-a','active'), ('00000000-0000-0000-0000-000000000002','Synthetic B','synthetic-b','active');
insert into public.school_branches(school_id,id,name) values ('00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000003','Demo'),('00000000-0000-0000-0000-000000000002','00000000-0000-0000-0000-000000000003','Demo');
insert into public.school_classes(school_id,id,branch_id,name,academic_year) values ('00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000003','00000000-0000-0000-0000-000000000003','Test A','2099'),('00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000004','00000000-0000-0000-0000-000000000003','Test B','2099'),('00000000-0000-0000-0000-000000000002','00000000-0000-0000-0000-000000000003','00000000-0000-0000-0000-000000000003','Test C','2099');
insert into public.school_students(school_id,id,class_id,user_id,student_number,display_name) values ('00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000003','00000000-0000-0000-0000-000000000003','00000000-0000-0000-0000-000000000014','1','Synthetic 1'),('00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000004','00000000-0000-0000-0000-000000000004',null,'2','Synthetic 2'),('00000000-0000-0000-0000-000000000002','00000000-0000-0000-0000-000000000003','00000000-0000-0000-0000-000000000003',null,'1','Synthetic 3');
insert into public.school_memberships values ('00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000011','owner',true),('00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000012','teacher',true),('00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000013','parent',true),('00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000014','student',true),('00000000-0000-0000-0000-000000000002','00000000-0000-0000-0000-000000000015','owner',false);
insert into schools_private.teacher_classes values ('00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000003','00000000-0000-0000-0000-000000000012');
insert into schools_private.guardians values ('00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000003','00000000-0000-0000-0000-000000000013',now());
insert into public.school_admissions(school_id,branch_id,applicant_name) values ('00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000003','Demo'),('00000000-0000-0000-0000-000000000002','00000000-0000-0000-0000-000000000003','Demo');
insert into public.school_attendance values ('00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000003','2099-01-01','present'),('00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000004','2099-01-01','present'),('00000000-0000-0000-0000-000000000002','00000000-0000-0000-0000-000000000003','2099-01-01','present');

set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000011',true);
do $$
declare s uuid:='00000000-0000-0000-0000-000000000001'; st uuid:='00000000-0000-0000-0000-000000000003';
req uuid:=gen_random_uuid(); pay uuid:=gen_random_uuid(); i uuid; receipt uuid;
begin
 i:=public.schools_issue_fee(s,st,'Tuition','GBP',12000,'2099-01-01',req);
 perform public.schools_issue_fee(s,'00000000-0000-0000-0000-000000000004','Tuition','GBP',12000,'2099-01-01',gen_random_uuid());
 if i<>public.schools_issue_fee(s,st,'Tuition','GBP',12000,'2099-01-01',req) then raise exception 'Invoice retry created another invoice'; end if;
 receipt:=public.schools_record_fee_payment(s,i,5000,'cash',pay);
 if receipt<>public.schools_record_fee_payment(s,i,5000,'cash',pay) then raise exception 'Payment retry receipt mismatch'; end if;
 if (select outstanding_minor from public.school_fee_balances where id=i) is distinct from 7000::bigint then raise exception 'Wrong balance'; end if;
 begin perform public.schools_record_fee_payment(s,i,5001,'cash',pay); raise exception 'Accepted changing a retry'; exception when invalid_parameter_value then null; end;
 begin perform public.schools_record_fee_payment(s,i,7001,'cash',gen_random_uuid()); raise exception 'Accepted overpayment'; exception when invalid_parameter_value then null; end;
 begin update public.school_fee_payments set amount_minor=1; raise exception 'Mutation accepted'; exception when insufficient_privilege then null; end;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000013',true);
do $$ begin
 if (select count(*) from public.school_fee_balances) <> 1 or (select count(*) from public.school_fee_payments) <> 1 then raise exception 'Wrong guardian access'; end if;
 begin perform public.schools_issue_fee('00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000003','Test','GBP',1,'2099-01-01',gen_random_uuid()); raise exception 'Guardian write accepted'; exception when insufficient_privilege then null; end;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000015',true);
do $$ begin if exists(select 1 from public.school_fee_balances) or exists(select 1 from public.school_fee_payments) then raise exception 'Cross-tenant read'; end if; end $$;
set local role anon;
do $$ begin if has_table_privilege(current_user,'public.school_fee_balances','SELECT') then raise exception 'Anonymous read granted'; end if; end $$;
rollback;
