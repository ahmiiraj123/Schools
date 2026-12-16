do $$
declare t uuid:='10000000-0000-4000-8000-000000000001';ref text; result jsonb; rows jsonb; inv uuid; c int;
begin
 perform set_config('qa.role','owner',false);perform set_config('qa.aal','aal2',false);
 select r.reference,i.id into strict ref,inv from schools_private.fee_bank_references r
 join public.school_fee_invoices i on i.school_id=r.school_id and i.id=r.invoice_id
 where r.school_id=t and i.label='Test USD fee';
 perform public.schools_bank_csv_mapping(t,'{"reference":"Memo","amount":"Credit","transaction":"Payment ID","fixedCurrency":"USD","currency":"","delimiter":"comma"}');
 if public.schools_bank_csv_mapping(t,null)->>'amount' is distinct from 'Credit' then raise exception 'Mapping did not persist';end if;
 rows:=jsonb_build_array(jsonb_build_object('row',2,'reference',ref,'amount','30.00','currency','USD','transaction','BANK-0001'));
 result:=public.schools_reconcile_bank_csv(t,rows,false);
 if result->0->>'status' is distinct from 'Will be Part-paid' then raise exception 'Partial not previewed: %',result;end if;
 if exists(select from public.school_fee_payments where school_id=t and invoice_id=inv) then raise exception 'Preview wrote a payment';end if;
 result:=public.schools_reconcile_bank_csv(t,jsonb_set(rows,'{0,expected}','12000'),true);
 if result->0->>'status' is distinct from 'Part-paid' then raise exception 'Partial not posted: %',result;end if;
 result:=public.schools_reconcile_bank_csv(t,jsonb_set(rows,'{0,expected}','9000'),true);
 if result->0->>'status' is distinct from 'Already imported or duplicate bank ID' then raise exception 'Duplicate was not blocked: %',result;end if;
 rows:=jsonb_set(jsonb_set(rows,'{0,transaction}','"BANK-0002"'),'{0,amount}','"90.00"');
 result:=public.schools_reconcile_bank_csv(t,jsonb_set(rows,'{0,expected}','12000'),true);
 if result->0->>'status' is distinct from 'Balance changed: preview again' then raise exception 'Stale balance not blocked: %',result;end if;
 result:=public.schools_reconcile_bank_csv(t,jsonb_set(jsonb_set(rows,'{0,expected}','9000'),'{0,currency}','"PKR"'),true);
 if result->0->>'status' is distinct from 'Currency mismatch' then raise exception 'Wrong currency not blocked: %',result;end if;
 result:=public.schools_reconcile_bank_csv(t,jsonb_set(rows,'{0,expected}','9000'),true);
 if result->0->>'status' is distinct from 'Paid' then raise exception 'Full balance not posted: %',result;end if;
 select count(*) into c from public.school_fee_payments where school_id=t and invoice_id=inv and method='bank_transfer';
 if c<>2 or exists(select from public.school_fee_balances where school_id=t and id=inv and outstanding_minor<>0) then raise exception 'Ledger wrong';end if;
 perform set_config('qa.role','student',false);
 begin perform public.schools_reconcile_bank_csv(t,rows,false);raise exception 'Student reached preview';exception when insufficient_privilege then null;end;
 perform set_config('qa.role','owner',false);perform set_config('qa.aal','aal1',false);
 begin perform public.schools_reconcile_bank_csv(t,rows,true);raise exception 'Unverified owner reached post';exception when insufficient_privilege then null;end;
 perform set_config('qa.aal','aal2',false);
 begin perform public.schools_reconcile_bank_csv('10000000-0000-4000-8000-000000000099',rows,true);raise exception 'Cross-tenant post';exception when insufficient_privilege then null;end;
end $$;
