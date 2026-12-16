do $$
declare t uuid:='10000000-0000-4000-8000-000000000001'; other uuid:='10000000-0000-4000-8000-000000000099';
 ref text; cnt int; result jsonb;
begin
 select r.reference into strict ref from schools_private.fee_bank_references r
 join public.school_fee_invoices i on i.school_id=r.school_id and i.id=r.invoice_id
 where r.school_id=t and i.label='Test USD fee';
 select count(*) into cnt from public.school_fee_payments where school_id=t;
 perform set_config('qa.role','owner',false);perform set_config('qa.aal','aal2',false);
 result:=public.schools_preview_bank_statement(t,array[ref,'SCH999999999999999']);
 if jsonb_array_length(result)<>1 or result->0->>'reference' is distinct from ref
 or result->0->>'currency' is distinct from 'USD' or result->0->>'outstanding_minor' is distinct from '12000' then
  raise exception 'Expected USD preview only';end if;
 if (select count(*) from public.school_fee_payments where school_id=t)<>cnt then raise exception 'Preview wrote a payment';end if;
 if has_function_privilege('anon','public.schools_preview_bank_statement(uuid,text[])','execute') then raise exception 'Anon can execute';end if;
 begin perform public.schools_preview_bank_statement(other,array[ref]);raise exception 'Cross-tenant permission';exception when insufficient_privilege then null;end;
 perform set_config('qa.aal','aal1',false);
 begin perform public.schools_preview_bank_statement(t,array[ref]);raise exception 'Unverified owner matched statement';exception when insufficient_privilege then null;end;
 perform set_config('qa.aal','aal2',false);perform set_config('qa.role','student',false);
 begin perform public.schools_preview_bank_statement(t,array[ref]);raise exception 'Student matched statement';exception when insufficient_privilege then null;end;
end $$;
