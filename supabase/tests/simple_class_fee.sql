insert into public.school_settings values('10000000-0000-4000-8000-000000000001','PKR');
insert into public.school_class_monthly_fees(school_id,class_id,starts_month,amount_minor,currency)
values('10000000-0000-4000-8000-000000000001','30000000-0000-4000-8000-000000000001',(date_trunc('month',now())+interval '4 months')::date,77000,'PKR');
set role authenticated;
select set_config('qa.role','owner',false);
do $$
declare t uuid:='10000000-0000-4000-8000-000000000001';c uuid:='30000000-0000-4000-8000-000000000001';
 m date:=date_trunc('month',now())::date;
begin
 perform public.schools_save_class_monthly_fee(t,c,90000);
 if not exists(select from public.school_class_monthly_fees where school_id=t and class_id=c and starts_month=m and amount_minor=90000 and currency='PKR') then
  raise exception 'Fee did not use the current school month and currency';end if;
 if exists(select from public.school_class_monthly_fees where school_id=t and class_id=c and starts_month>m) then raise exception 'Old future rate would override simple save';end if;
 perform public.schools_save_class_monthly_fee(t,c,0);
 if not exists(select from public.school_class_monthly_fees where school_id=t and class_id=c and starts_month=m and amount_minor=0) then raise exception 'Zero did not disable new bills';end if;
 if not exists(select from public.school_fee_invoices where billing_month='2026-12-01' and amount_minor=5000) then raise exception 'Existing invoice changed';end if;
 perform set_config('qa.role','student',false);
 begin perform public.schools_save_class_monthly_fee(t,c,12345);
 raise exception 'Student changed fee'; exception when insufficient_privilege then null;end;
end $$;
reset role;
