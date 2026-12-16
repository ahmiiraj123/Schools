begin;
create table schools_private.bank_csv_mappings(
 school_id uuid primary key references public.schools(id) on delete cascade,
 mapping jsonb not null
);
create table schools_private.bank_csv_credits(
 school_id uuid not null references public.schools(id) on delete cascade,
 credit_key bytea not null,
 payment_id uuid not null,
 primary key(school_id,credit_key),
 unique(school_id,payment_id),
 foreign key(school_id,payment_id) references public.school_fee_payments(school_id,id)
);
alter table schools_private.bank_csv_mappings enable row level security;
alter table schools_private.bank_csv_credits enable row level security;
revoke all on schools_private.bank_csv_mappings,schools_private.bank_csv_credits from public,anon,authenticated,service_role;

create function schools_private.require_bank_csv_owner(s uuid) returns void
language plpgsql stable set search_path='' as $$
begin
 if (select auth.jwt()->>'aal') is distinct from 'aal2'
 or not coalesce(schools_private.has_role(s,array['owner']::public.school_role[]),false)
 or not exists(select from public.schools where id=s and status='active') then
  raise exception 'Verified school owner access required' using errcode='42501';
 end if;
end $$;
revoke all on function schools_private.require_bank_csv_owner(uuid) from public,anon,authenticated,service_role;

create function public.schools_bank_csv_mapping(p_school_id uuid,p_mapping jsonb default null)
returns jsonb language plpgsql security definer set search_path='' as $$
declare m jsonb;
begin
 perform schools_private.require_bank_csv_owner(p_school_id);
 if p_mapping is null then
  select mapping into m from schools_private.bank_csv_mappings where school_id=p_school_id;
  return coalesce(m,'{}'::jsonb);
 end if;
 if jsonb_typeof(p_mapping) is distinct from 'object' or pg_column_size(p_mapping)>2500 then
  raise exception 'Invalid column mapping' using errcode='22023';
 end if;
 if exists(select from jsonb_each(p_mapping) e where jsonb_typeof(e.value)<>'string'
  or e.key not in ('reference','amount','transaction','currency','name','date','direction','creditValue','fixedCurrency','delimiter')
  or length(e.value#>>'{}')>120 or (e.value#>>'{}')~'[[:cntrl:]]')
 or nullif(btrim(p_mapping->>'reference'),'') is null or nullif(btrim(p_mapping->>'amount'),'') is null
 or nullif(btrim(p_mapping->>'transaction'),'') is null
 or (nullif(btrim(p_mapping->>'direction'),'') is not null and nullif(btrim(p_mapping->>'creditValue'),'') is null)
 or coalesce(p_mapping->>'delimiter','') not in ('comma','semicolon','tab')
 or ((nullif(btrim(p_mapping->>'currency'),'') is null) =
     (nullif(btrim(p_mapping->>'fixedCurrency'),'') is null))
 or (nullif(btrim(p_mapping->>'fixedCurrency'),'') is not null and not exists(
  select from schools_private.fee_currencies where code=p_mapping->>'fixedCurrency'))
 or exists(select from jsonb_each_text(p_mapping) e where e.key in ('reference','amount','transaction','currency','name','date','direction')
   and btrim(e.value)<>'' group by lower(btrim(e.value)) having count(*)>1) then
  raise exception 'Invalid column mapping' using errcode='22023';
 end if;
 insert into schools_private.bank_csv_mappings(school_id,mapping) values(p_school_id,p_mapping)
 on conflict(school_id) do update set mapping=excluded.mapping;
 return p_mapping;
end $$;

create function public.schools_reconcile_bank_csv(p_school_id uuid,p_rows jsonb,p_post boolean default false)
returns jsonb language plpgsql security definer set search_path='' as $$
declare a jsonb; answer jsonb:='[]'; preview_balances jsonb:='{}'; row_num integer; ref text; cur text; amount text; tx text; k bytea;
 i public.school_fee_invoices; available bigint; units bigint; outcome text; req uuid; payment uuid;
begin
 perform schools_private.require_bank_csv_owner(p_school_id);
 if p_post is null or jsonb_typeof(p_rows) is distinct from 'array' or pg_column_size(p_rows)>65000 then
  raise exception 'Invalid bank credits' using errcode='22023';
 end if;
 if jsonb_array_length(p_rows)>100 then raise exception 'Use at most 100 credits' using errcode='22023';end if;
 if exists(select from jsonb_array_elements(p_rows) e where jsonb_typeof(e)<>'object' or coalesce(e->>'row','')!~'^[1-9][0-9]{0,2}$')
 or exists(select from jsonb_array_elements(p_rows) e group by e->>'row' having count(*)>1) then
  raise exception 'Invalid CSV row numbers' using errcode='22023';
 end if;
 if p_post then perform pg_advisory_xact_lock(hashtextextended(p_school_id::text||':bank-csv-import',0));end if;
 for a in select value from jsonb_array_elements(p_rows) loop
  row_num:=(a->>'row')::integer;ref:=a->>'reference';cur:=a->>'currency';amount:=a->>'amount';tx:=upper(btrim(a->>'transaction'));
  outcome:=null;available:=null;
  if coalesce(ref,'')!~'^SCH[0-9]{15}$' then outcome:='Invalid challan reference';
  elsif coalesce(cur,'')!~'^[A-Z]{3}$' then outcome:='Invalid currency';
  elsif coalesce(amount,'')!~'^[0-9]{1,10}(\.[0-9]{1,4})?$' then outcome:='Invalid credit amount';
  elsif coalesce(length(tx),0) not between 1 and 120 or tx~'[[:cntrl:]]' then outcome:='Invalid bank transaction ID';
  elsif (select count(*) from jsonb_array_elements(p_rows) e where upper(btrim(e->>'transaction'))=tx)>1 then outcome:='Duplicate transaction in file';
  else
   k:=sha256(convert_to(tx,'UTF8'));
   if exists(select from schools_private.bank_csv_credits x where x.school_id=p_school_id and x.credit_key=k) then
    outcome:='Already imported or duplicate bank ID';
   else
    select b.* into i from schools_private.fee_bank_references r join public.school_fee_invoices b on b.school_id=r.school_id and b.id=r.invoice_id
     where r.school_id=p_school_id and r.reference=ref;
    if not found then outcome:='Invoice not found';
    elsif i.currency<>cur then outcome:='Currency mismatch';
    elsif length(split_part(amount,'.',2))>i.minor_digits
       or amount::numeric*power(10::numeric,i.minor_digits) not between 1 and 1000000000000 then outcome:='Invalid credit amount';
    else
     units:=(amount::numeric*power(10::numeric,i.minor_digits))::bigint;
     if p_post then
      perform 1 from public.school_fee_invoices b where b.school_id=p_school_id and b.id=i.id for update;
     end if;
     select outstanding_minor into available from public.school_fee_balances b where b.school_id=p_school_id and b.id=i.id;
     if not p_post and preview_balances ? i.id::text then available:=(preview_balances->>i.id::text)::bigint;end if;
     if exists(select from public.school_fee_payments p where p.school_id=p_school_id and p.invoice_id=i.id and p.method='bank_transfer'
       and not exists(select from schools_private.bank_csv_credits x where x.school_id=p.school_id and x.payment_id=p.id)) then
      outcome:='Existing manual bank payment: review';
     elsif available<=0 then outcome:='No balance due';
     elsif units>available then outcome:='Exceeds balance';
     elsif p_post and ((case when coalesce(a->>'expected','')~'^[0-9]{1,18}$' then (a->>'expected')::bigint end) is distinct from available) then
      outcome:='Balance changed: preview again';
     elsif p_post then
      req:=gen_random_uuid();
      perform public.schools_record_fee_payment(p_school_id,i.id,units,'bank_transfer',req);
      select p.id into strict payment from public.school_fee_payments p where p.school_id=p_school_id and p.request_id=req;
      insert into schools_private.bank_csv_credits(school_id,credit_key,payment_id) values(p_school_id,k,payment);
      perform schools_private.log_write(p_school_id,'fee.bank_csv_payment_recorded',payment);
      outcome:=case when units=available then 'Paid' else 'Part-paid' end;
     else
      preview_balances:=jsonb_set(preview_balances,array[i.id::text],to_jsonb(available-units));
      outcome:=case when units=available then 'Will be Paid' else 'Will be Part-paid' end;
     end if;
    end if;
   end if;
  end if;
  answer:=answer||jsonb_build_array(jsonb_build_object('row',row_num,'status',outcome,'before',available));
 end loop;
 return answer;
end $$;
revoke all on function public.schools_bank_csv_mapping(uuid,jsonb),public.schools_reconcile_bank_csv(uuid,jsonb,boolean) from public,anon,authenticated,service_role;
grant execute on function public.schools_bank_csv_mapping(uuid,jsonb),public.schools_reconcile_bank_csv(uuid,jsonb,boolean) to authenticated;
commit;
