-- Fixture calls an explicit date and does not touch production.
do $$
declare
 s uuid:='10000000-0000-4000-8000-000000000001';b uuid:='20000000-0000-4000-8000-000000000001';
 c uuid:='30000000-0000-4000-8000-000000000001';c2 uuid:='30000000-0000-4000-8000-000000000002';
 u uuid:='40000000-0000-4000-8000-000000000001';u2 uuid:='40000000-0000-4000-8000-000000000002';
 a uuid; n int; fee uuid;
begin
 insert into public.schools values(s,'active');
 insert into public.school_classes values(s,c,b,'Grade 8A'),(s,c2,b,'Grade 9');
 insert into public.school_students values(s,u,c,'50000000-0000-4000-8000-000000000001','Student A'),(s,u2,c,'50000000-0000-4000-8000-000000000002','Student B');
 insert into public.school_class_monthly_fees(school_id,class_id,starts_month,amount_minor,currency) values(s,c,'2026-12-01',5000,'GBP'),(s,c2,'2026-12-01',7000,'GBP');
 n:=schools_private.generate_monthly_class_fees(s,'2026-12-16');
 if n<>2 or not exists(select from public.school_fee_invoices where student_id=u and billing_month='2026-12-01' and amount_minor=5000) then
  raise exception 'A mid-month enrolment must receive the full monthly fee';end if;
 if schools_private.generate_monthly_class_fees(s,'2026-12-17')<>0 then raise exception 'Duplicate monthly invoice';end if;
 update public.school_students set class_id=c2 where id=u;
 if schools_private.generate_monthly_class_fees(s,'2026-12-18')<>0 then raise exception 'Duplicate after class change';end if;
 insert into public.school_fee_additions(school_id,student_id,label,kind,currency,amount_minor,target_month,request_id)
 values(s,u,'Late fine','fine','GBP',500,'2027-01-01',gen_random_uuid()) returning id into a;
 n:=schools_private.generate_monthly_class_fees(s,'2027-01-01');
 if n<>2 or not exists(select from public.school_fee_invoices where student_id=u and billing_month='2027-01-01' and amount_minor=7500 and tuition_minor=7000) then raise exception 'Next-month fee or add-on incorrect';end if;
 if not exists(select from public.school_fee_additions where id=a and invoice_id is not null) then raise exception 'Add-on not attached';end if;
 select id into fee from public.school_fee_invoices where student_id=u and billing_month='2027-01-01';
 insert into public.school_fee_payments(school_id,invoice_id,amount_minor,method,request_id) values(s,fee,3000,'bank_transfer',gen_random_uuid());
end $$;
set role authenticated;
select set_config('qa.role','student',false);
do $$
declare t uuid:='10000000-0000-4000-8000-000000000001'; b uuid:='20000000-0000-4000-8000-000000000001';
 u2 uuid:='40000000-0000-4000-8000-000000000002'; q jsonb;
begin
 q:=public.schools_monthly_fee_report(t,b,null,'all');
 if jsonb_array_length(q)<>2 or q->0->>'state' is distinct from 'part-paid' or q->0->'payments'->0->>'method' is distinct from 'bank_transfer'
   or q->0->'additions'->0->>'label' is distinct from 'Late fine' then raise exception 'Student payment history failed: %',q;end if;
 if exists(select from public.school_fee_invoices i where i.student_id=u2) then raise exception 'Another student invoice leaked';end if;
 begin perform public.schools_set_monthly_class_fee(t,'30000000-0000-4000-8000-000000000001','2027-01-01',500);
 raise exception 'Student changed class rates'; exception when insufficient_privilege then null;end;
 perform set_config('qa.role','owner',false);
 q:=public.schools_monthly_fee_report(t,b,'2027-01-01','unpaid');
 if jsonb_array_length(q)<>1 or q->0->>'student_name' is distinct from 'Student B' then raise exception 'Admin unpaid filter failed: %',q;end if;
end $$;
reset role;
