set role authenticated;
select set_config('qa.role','owner',false);
do $$
declare t uuid:='10000000-0000-4000-8000-000000000001';u uuid:='40000000-0000-4000-8000-000000000001'; other_u uuid:='40000000-0000-4000-8000-000000000002';
 c uuid:='30000000-0000-4000-8000-000000000001'; c2 uuid:='30000000-0000-4000-8000-000000000002';
 gb uuid; pk uuid; us uuid; jp uuid; kw uuid; other uuid; r jsonb; ref text; m date:=date_trunc('month',now())::date;
begin
 pk:=public.schools_issue_fee(t,u,'Test PKR fee','PKR',250000,date '2027-01-31',gen_random_uuid());
 us:=public.schools_issue_fee(t,u,'Test USD fee','USD',12000,date '2027-01-31',gen_random_uuid());
 gb:=public.schools_issue_fee(t,u,'Test GBP fee','GBP',6000,date '2027-01-31',gen_random_uuid());
 jp:=public.schools_issue_fee(t,u,'Test JPY fee','JPY',6000,date '2027-01-31',gen_random_uuid());
 kw:=public.schools_issue_fee(t,u,'Test KWD fee','KWD',12345,date '2027-01-31',gen_random_uuid());
 other:=public.schools_issue_fee(t,other_u,'Other pupil','PKR',250000,date '2027-01-31',gen_random_uuid());
 r:=public.schools_fee_invoice_document(t,pk);ref:=r->>'reference';
 if ref is null or r->'bank'<>'null'::jsonb or r->>'currency'<>'PKR' then raise exception 'Plain invoice unavailable without bank settings';end if;
 if (public.schools_fee_invoice_document(t,jp)->>'minor_digits')::int<>0 or (public.schools_fee_invoice_document(t,kw)->>'minor_digits')::int<>3 then raise exception 'Invoice currency precision incorrect';end if;
 begin perform public.schools_billing_settings(t,'save_bank','{"currency":"PKR","country":"PK","bank_name":"Fixture bank","recipient_name":"Fixture school","account":"PK001234"}');
 raise exception 'Unverified owner changed bank';exception when insufficient_privilege then null;end;
 perform set_config('qa.aal','aal2',false);
 perform public.schools_save_bank_payment_settings(t,'Fixture legacy UK bank','123456','12345678',null);
 r:=public.schools_fee_invoice_document(t,gb);
 if r->'bank'->>'routing' is distinct from '123456' then raise exception 'Legacy GBP instructions lost';end if;
 perform public.schools_billing_settings(t,'save_bank','{"currency":"PKR","country":"PK","bank_name":"Fixture bank","recipient_name":"Fixture school","account":"PK001234"}');
 begin perform public.schools_billing_settings(t,'save_bank','{"currency":"USD","country":"US","bank_name":"Fixture bank","recipient_name":"Fixture school","account":"123456789","routing":"123"}');
 raise exception 'Invalid US routing accepted';exception when invalid_parameter_value then null;end;
 perform public.schools_billing_settings(t,'save_bank','{"currency":"USD","country":"US","bank_name":"Fixture bank","recipient_name":"Fixture school","account":"123456789","routing":"123456789"}');
 begin perform public.schools_billing_settings(t,'save_profile','{"country":"US","currency":"USD","issuer_name":"Fixture School USA"}');
 raise exception 'Active old-currency fees allowed implicit conversion';exception when invalid_parameter_value then null;end;
 -- Disable each old class rate deliberately; previously issued bills stay constant.
 perform public.schools_save_class_monthly_fee(t,c,0);
 perform public.schools_save_class_monthly_fee(t,c2,0);
 perform public.schools_billing_settings(t,'save_profile','{"country":"US","currency":"USD","issuer_name":"Fixture School USA","issuer_address":"123 Fictional Lane"}');
 perform public.schools_save_class_monthly_fee(t,c2,17500);
 if not exists(select from public.school_class_monthly_fees f where f.school_id=t and f.class_id=c2 and f.starts_month=m and f.currency='USD' and f.amount_minor=17500) then
  raise exception 'Automatic USD class rate could not be set';end if;
 perform set_config('qa.role','student',false);
 r:=public.schools_fee_invoice_document(t,pk);
 if (r->>'amount_minor')::int<>250000 or r->>'currency'<>'PKR' or r->>'reference' is distinct from ref
   or r->'bank'->>'account' is distinct from 'PK001234' or r->'bank'->>'country'<>'PK' then
  raise exception 'Old PKR bill changed or received wrong bank account';end if;
 r:=public.schools_fee_invoice_document(t,us);
 if r->'bank'->>'country' is distinct from 'US' or r->'bank'->>'routing' is distinct from '123456789' then raise exception 'Missing USD-specific instructions';end if;
 begin perform public.schools_fee_invoice_document(t,other);raise exception 'Another student’s invoice exposed';exception when insufficient_privilege then null;end;
 begin perform public.schools_billing_settings(t,'read_bank','{"currency":"USD"}');raise exception 'Student could read bank settings';exception when insufficient_privilege then null;end;
 perform set_config('qa.role','owner',false);
 perform public.schools_billing_settings(t,'disable_bank','{"currency":"GBP","country":"GB"}');
 if public.schools_fee_invoice_document(t,gb)->'bank' is distinct from 'null'::jsonb then raise exception 'Disabled GBP account fell back to legacy details';end if;
 perform public.schools_record_fee_payment(t,pk,250000,'cash',gen_random_uuid());
 r:=public.schools_fee_invoice_document(t,pk);
 if r->'bank'<>'null'::jsonb or r->>'outstanding_minor'<>'0' then raise exception 'A paid invoice still exposed a payment slip';end if;
end $$;
reset role;

do $$
declare t uuid:='10000000-0000-4000-8000-000000000001'; m date:=(date_trunc('month',now())+interval '4 months')::date; n int; seen jsonb;
begin
 n:=schools_private.generate_monthly_class_fees(t,m);
 select jsonb_agg(jsonb_build_object('month',i.billing_month,'currency',i.currency,'amount',i.amount_minor,'precision',i.minor_digits)) into seen from public.school_fee_invoices i where i.school_id=t and i.billing_month=m;
 if n<>1 or not exists(
  select from public.school_fee_invoices where school_id=t and billing_month=m and currency='USD' and amount_minor=17500 and minor_digits=2) then
  raise exception 'Scheduled tuition did not generate the USD invoice: count %, rows %',n,seen;
 end if;
end $$;
