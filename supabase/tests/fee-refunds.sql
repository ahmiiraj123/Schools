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
declare t uuid:='00000000-0000-0000-0000-000000000001'; st uuid:='00000000-0000-0000-0000-000000000003';
 p uuid; i uuid; ref uuid; req uuid:=gen_random_uuid();
begin
 i:=public.schools_issue_fee(t,st,'Tuition','GBP',12000,'2099-01-01',gen_random_uuid());
 perform public.schools_record_fee_payment(t,i,12000,'cash',gen_random_uuid());
 select id into p from public.school_fee_payments where invoice_id=i;
 perform set_config('test.payment',p::text,true);
 ref:=public.schools_record_fee_refund(t,p,5000,'Returned externally',req);
 if ref<>public.schools_record_fee_refund(t,p,5000,'Returned externally',req) then raise exception 'Duplicate retry'; end if;
 begin perform public.schools_record_fee_refund(t,p,5001,'Returned externally',req); raise exception 'Retry mismatch accepted'; exception when invalid_parameter_value then null; end;
 begin perform public.schools_record_fee_refund(t,p,7001,'Returned externally',gen_random_uuid()); raise exception 'Over-refund accepted'; exception when invalid_parameter_value then null; end;
 if not exists(select 1 from public.school_fee_balances where id=i and paid_minor=7000 and outstanding_minor=5000 and refunded_minor=5000) then raise exception 'Incorrect partial refund balance'; end if;
 perform public.schools_record_fee_refund(t,p,7000,'Remaining external refund',gen_random_uuid());
 if not exists(select 1 from public.school_fee_balances where id=i and paid_minor=0 and outstanding_minor=12000 and refunded_minor=12000) then raise exception 'Incorrect full refund balance'; end if;
 perform public.schools_record_fee_payment(t,i,12000,'cash',gen_random_uuid());
 if not exists(select 1 from public.school_fee_balances where id=i and paid_minor=12000 and outstanding_minor=0 and refunded_minor=12000) then raise exception 'Incorrect repayment balance'; end if;
 begin delete from public.school_fee_refunds; raise exception 'Refund deletion allowed'; exception when insufficient_privilege then null; end;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000013',true);
do $$begin
 if (select count(*) from public.school_fee_refunds)<>2 then raise exception 'Linked guardian cannot read own refund'; end if;
 begin perform public.schools_record_fee_refund('00000000-0000-0000-0000-000000000001',current_setting('test.payment')::uuid,1,'Test',gen_random_uuid()); raise exception 'Guardian refund accepted'; exception when insufficient_privilege then null; end;
end$$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000015',true);
do $$begin if exists(select 1 from public.school_fee_refunds) then raise exception 'Refund tenant leak'; end if; end$$;
reset role;
do $$begin if (select count(*) from schools_private.audit_log where action='fee.refund_recorded')<>2 then raise exception 'Refund audit missing or duplicated'; end if; end$$;
rollback;
