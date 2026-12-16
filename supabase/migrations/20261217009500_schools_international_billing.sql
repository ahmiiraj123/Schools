begin;
-- ISO 4217 catalogue; existing invoice values retain the precision they were issued with.
create table schools_private.fee_currencies(code text primary key, digits smallint not null check(digits between 0 and 4));
revoke all on schools_private.fee_currencies from public,anon,authenticated;
insert into schools_private.fee_currencies values
('AED',2),('AFN',2),('ALL',2),('AMD',2),('ANG',2),('AOA',2),('ARS',2),('AUD',2),('AWG',2),('AZN',2),('BAM',2),('BBD',2),('BDT',2),('BHD',3),('BIF',0),('BMD',2),('BND',2),('BOB',2),('BRL',2),('BSD',2),('BTN',2),('BWP',2),('BYN',2),('BZD',2),('CAD',2),('CDF',2),('CHF',2),('CLF',4),('CLP',0),('CNY',2),('COP',2),('CRC',2),('CUP',2),('CVE',2),('CZK',2),('DJF',0),('DKK',2),('DOP',2),('DZD',2),('EGP',2),('ERN',2),('ETB',2),('EUR',2),('FJD',2),('FKP',2),('GBP',2),('GEL',2),('GHS',2),('GIP',2),('GMD',2),('GNF',0),('GTQ',2),('GYD',2),('HKD',2),('HNL',2),('HTG',2),('HUF',2),('IDR',2),('ILS',2),('INR',2),('IQD',3),('IRR',2),('ISK',0),('JMD',2),('JOD',3),('JPY',0),('KES',2),('KGS',2),('KHR',2),('KMF',0),('KPW',2),('KRW',0),('KWD',3),('KYD',2),('KZT',2),('LAK',2),('LBP',2),('LKR',2),('LRD',2),('LSL',2),('LYD',3),('MAD',2),('MDL',2),('MGA',2),('MKD',2),('MMK',2),('MNT',2),('MOP',2),('MRU',2),('MUR',2),('MVR',2),('MWK',2),('MXN',2),('MYR',2),('MZN',2),('NAD',2),('NGN',2),('NIO',2),('NOK',2),('NPR',2),('NZD',2),('OMR',3),('PAB',2),('PEN',2),('PGK',2),('PHP',2),('PKR',2),('PLN',2),('PYG',0),('QAR',2),('RON',2),('RSD',2),('RUB',2),('RWF',0),('SAR',2),('SBD',2),('SCR',2),('SDG',2),('SEK',2),('SGD',2),('SHP',2),('SLE',2),('SOS',2),('SRD',2),('SSP',2),('STN',2),('SVC',2),('SYP',2),('SZL',2),('THB',2),('TJS',2),('TMT',2),('TND',3),('TOP',2),('TRY',2),('TTD',2),('TWD',2),('TZS',2),('UAH',2),('UGX',0),('USD',2),('UYI',0),('UYU',2),('UYW',4),('UZS',2),('VES',2),('VND',0),('VUV',0),('WST',2),('XAF',0),('XCD',2),('XCG',2),('XOF',0),('XPF',0),('YER',2),('ZAR',2),('ZMW',2),('ZWG',2)
;
alter table public.school_class_monthly_fees drop constraint school_class_monthly_fees_currency_check,
 add constraint school_class_monthly_fees_currency_iso check(currency ~ '^[A-Z]{3}$');
alter table public.school_fee_additions drop constraint school_fee_additions_currency_check,
 add constraint school_fee_additions_currency_iso check(currency ~ '^[A-Z]{3}$');
alter table public.school_fee_invoices add column minor_digits smallint not null default 2 check(minor_digits between 0 and 4);
create function schools_private.stamp_invoice_minor_digits()
returns trigger language plpgsql security definer set search_path='' as $$
begin
 select c.digits into new.minor_digits from schools_private.fee_currencies c where c.code=new.currency;
 if not found then raise exception 'Choose a supported billing currency' using errcode='22023';end if;
 return new;
end $$;
revoke all on function schools_private.stamp_invoice_minor_digits() from public,anon,authenticated;
create trigger stamp_invoice_minor_digits before insert on public.school_fee_invoices
 for each row execute function schools_private.stamp_invoice_minor_digits();

create or replace view public.school_fee_balances with (security_invoker=true) as
 select i.school_id,i.id,i.student_id,i.label,i.currency,i.amount_minor,i.due_date,i.created_at,
 (coalesce(p.paid,0)-coalesce(r.refunded,0))::bigint as paid_minor,
 (i.amount_minor-coalesce(p.paid,0)+coalesce(r.refunded,0))::bigint as outstanding_minor,
 coalesce(r.refunded,0)::bigint as refunded_minor,i.billing_month,i.billed_class_id,i.tuition_minor,i.minor_digits
 from public.school_fee_invoices i
 left join lateral (select sum(x.amount_minor) paid from public.school_fee_payments x where x.school_id=i.school_id and x.invoice_id=i.id) p on true
 left join lateral (select sum(x.amount_minor) refunded from public.school_fee_refunds x where x.school_id=i.school_id and x.invoice_id=i.id) r on true;
create or replace function schools_private.set_monthly_class_fee(p_school uuid,p_class uuid,p_month date,p_amount_minor bigint)
returns integer language plpgsql security definer set search_path='' as $$
declare today date:=(statement_timestamp() at time zone schools_private.planning_zone(p_school))::date; fee_currency text;
begin
 if not coalesce(schools_private.has_role(p_school,array['owner','administrator']::public.school_role[]),false) then
  raise exception 'Only the owner or an administrator can set class fees' using errcode='42501';end if;
 if p_month is null or not isfinite(p_month) or extract(day from p_month)<>1 or p_month<date_trunc('month',today)::date
   or p_month>(date_trunc('month',today)+interval '12 months')::date or p_amount_minor is null or p_amount_minor not between 0 and 1000000000
   or not exists(select from public.school_classes c where c.school_id=p_school and c.id=p_class) then
  raise exception 'Select a class, a current or future start month, and a valid fee' using errcode='22023';end if;
 perform pg_advisory_xact_lock(hashtextextended(p_school::text||':monthly-fees',0));
 select coalesce((select currency from public.school_settings where school_id=p_school),'GBP') into fee_currency;
 if not exists(select from schools_private.fee_currencies where code=fee_currency) then raise exception 'Choose a supported billing currency' using errcode='22023';end if;
 insert into public.school_class_monthly_fees(school_id,class_id,starts_month,amount_minor,currency)
 values(p_school,p_class,p_month,p_amount_minor,fee_currency)
 on conflict(school_id,class_id,starts_month) do update set amount_minor=excluded.amount_minor,currency=excluded.currency,updated_at=statement_timestamp();
 if p_month=date_trunc('month',today)::date then return schools_private.generate_monthly_class_fees(p_school,today);end if;
 return 0;
end $$;
create or replace function schools_private.add_next_month_fee(p_school uuid,p_student uuid,p_kind text,p_label text,p_minor bigint,p_request uuid,p_branch uuid)
returns uuid language plpgsql security definer set search_path='' as $$
declare existing public.school_fee_additions%rowtype; target date; fee_currency text;
begin
 if not coalesce(schools_private.has_role(p_school,array['owner','administrator','accountant']::public.school_role[]),false) then
  raise exception 'Finance access required' using errcode='42501';end if;
 if p_request is null or p_kind not in ('fine','expense') or p_kind is null or p_label is null or length(btrim(p_label)) not between 1 and 120
   or p_minor is null or p_minor not between 1 and 1000000000
   or not exists(select from public.school_students st join public.school_classes c on c.school_id=st.school_id and c.id=st.class_id
    where st.school_id=p_school and st.id=p_student and (p_branch is null or c.branch_id=p_branch)) then
  raise exception 'Select an enrolled student and enter a description and positive amount' using errcode='22023';end if;
 perform pg_advisory_xact_lock(hashtextextended(p_school::text||':monthly-fees',0));
 target:=(date_trunc('month',statement_timestamp() at time zone schools_private.planning_zone(p_school))+interval '1 month')::date;
 select coalesce((select f.currency from public.school_students st join public.school_class_monthly_fees f
   on f.school_id=st.school_id and f.class_id=st.class_id where st.school_id=p_school and st.id=p_student and f.starts_month<=target
   order by f.starts_month desc limit 1),(select currency from public.school_settings where school_id=p_school),'GBP') into fee_currency;
 if not exists(select from schools_private.fee_currencies where code=fee_currency) then raise exception 'Choose a supported billing currency' using errcode='22023';end if;
 insert into public.school_fee_additions(school_id,student_id,kind,label,amount_minor,target_month,request_id,currency)
 values(p_school,p_student,p_kind,btrim(p_label),p_minor,target,p_request,fee_currency) on conflict(school_id,request_id) do nothing;
 select * into strict existing from public.school_fee_additions where school_id=p_school and request_id=p_request;
 if (existing.student_id,existing.kind,existing.label,existing.amount_minor) is distinct from (p_student,p_kind,btrim(p_label),p_minor) then
  raise exception 'Request already used with different details' using errcode='22023';end if;
 return existing.id;
end $$;

create table schools_private.school_billing_profiles(
 school_id uuid primary key references public.schools(id),
 country text not null check(country ~ '^[A-Z]{2}$'),
 issuer_name text check(length(issuer_name) between 1 and 120),
 issuer_address text check(length(issuer_address) between 1 and 400)
);
create table schools_private.school_billing_bank_accounts(
 school_id uuid not null references public.schools(id), currency text not null references schools_private.fee_currencies(code),
 enabled boolean not null, country text not null check(country ~ '^[A-Z]{2}$'),
 bank_name text check(length(bank_name) between 1 and 120),
 recipient_name text check(length(recipient_name) between 1 and 120),
 account text check(length(account) between 1 and 64),
 routing text check(length(routing) between 1 and 64),
 swift text check(length(swift) between 1 and 20),
 instructions text check(length(instructions) between 1 and 500),
 primary key(school_id,currency),
 check(not enabled or (bank_name is not null and recipient_name is not null and account is not null))
);
alter table schools_private.school_billing_profiles enable row level security;
alter table schools_private.school_billing_bank_accounts enable row level security;
revoke all on schools_private.school_billing_profiles,schools_private.school_billing_bank_accounts from public,anon,authenticated;

create function schools_private.get_invoice_bank(p_school uuid,p_currency text)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare a schools_private.school_billing_bank_accounts%rowtype; u schools_private.fee_bank_settings%rowtype;
begin
 select * into a from schools_private.school_billing_bank_accounts where school_id=p_school and currency=p_currency;
 if found then
  if not a.enabled then return null;end if;
  return jsonb_build_object('country',a.country,'bank_name',a.bank_name,'recipient_name',a.recipient_name,
   'account',a.account,'routing',a.routing,'swift',a.swift,'instructions',a.instructions);
 end if;
 if p_currency='GBP' then
  select * into u from schools_private.fee_bank_settings where school_id=p_school;
  if found then return jsonb_build_object('country','GB','recipient_name',u.recipient_name,'account',u.account_number,
   'routing',u.sort_code,'instructions',u.instructions);end if;
 end if;
 return null;
end $$;
revoke all on function schools_private.get_invoice_bank(uuid,text) from public,anon,authenticated;

create function schools_private.school_billing_settings(p_school uuid,p_action text,p_input jsonb)
returns jsonb language plpgsql security definer set search_path='' as $$
declare cfg schools_private.school_billing_profiles%rowtype; co text; curr text; title text; addr text; nm text; recipient text; acct text; rout text; sw text; instructions text; school_name text; enabled boolean;
begin
 if not coalesce(schools_private.has_role(p_school,array['owner']::public.school_role[]),false) then raise exception 'School owner access required' using errcode='42501';end if;
 select name into school_name from public.schools where id=p_school and status='active';
 if not found then raise exception 'School is not active' using errcode='42501';end if;
 if p_action not in ('read','save_profile','read_bank','save_bank','disable_bank') or p_action is null or jsonb_typeof(p_input) is distinct from 'object' or pg_column_size(p_input)>8000 then
  raise exception 'Invalid billing settings request' using errcode='22023';end if;
 if p_action in ('read_bank','save_bank','disable_bank') and (select auth.jwt()->>'aal') is distinct from 'aal2' then raise exception 'Verify with your authenticator to view or change bank details' using errcode='42501';end if;
 select * into cfg from schools_private.school_billing_profiles where school_id=p_school;
 select coalesce((select s.currency from public.school_settings s where s.school_id=p_school),'GBP') into curr;
 if p_action='save_profile' then
  co:=upper(btrim(p_input->>'country'));curr:=upper(btrim(p_input->>'currency'));
  title:=nullif(btrim(p_input->>'issuer_name'),'');addr:=nullif(btrim(p_input->>'issuer_address'),'');
  if co is null or co !~ '^[A-Z]{2}$' or not exists(select from schools_private.fee_currencies where code=curr) or length(title)>120 or length(addr)>400 then
   raise exception 'Choose a school country and supported billing currency' using errcode='22023';end if;
  perform pg_advisory_xact_lock(hashtextextended(p_school::text||':monthly-fees',0));
  -- Store the original ISO currency with every invoice. Updating this setting never rewrites old bills.
  if exists(select from public.school_class_monthly_fees f where f.school_id=p_school and f.amount_minor>0 and f.currency<>curr
   and (f.starts_month>date_trunc('month',statement_timestamp() at time zone schools_private.planning_zone(p_school))::date
    or not exists(select from public.school_class_monthly_fees k where k.school_id=f.school_id and k.class_id=f.class_id
     and k.starts_month>f.starts_month and k.starts_month<=date_trunc('month',statement_timestamp() at time zone schools_private.planning_zone(p_school))::date))) then
   raise exception 'Set active class fees to zero before changing currency, then enter new amounts in the new currency' using errcode='22023';end if;
  if exists(select from public.school_fee_additions where school_id=p_school and invoice_id is null and currency<>curr) then
   raise exception 'There are extra charges waiting in the old currency. Bill or resolve them before changing currency' using errcode='22023';end if;
  insert into schools_private.school_billing_profiles(school_id,country,issuer_name,issuer_address)
  values(p_school,co,title,addr) on conflict(school_id) do update set country=excluded.country,issuer_name=excluded.issuer_name,issuer_address=excluded.issuer_address;
  insert into public.school_settings(school_id,timezone,currency,language,brand_name)
  values(p_school,'UTC',curr,'en',left(school_name,120))
  on conflict(school_id) do update set currency=excluded.currency,updated_at=statement_timestamp();
  perform schools_private.log_write(p_school,'fee.billing_profile.save',p_school);
  select * into cfg from schools_private.school_billing_profiles where school_id=p_school;
 elsif p_action in ('read_bank','save_bank','disable_bank') then
  curr:=upper(btrim(p_input->>'currency'));
  if not exists(select from schools_private.fee_currencies where code=curr) then raise exception 'Choose a supported bank account currency' using errcode='22023';end if;
  if p_action<>'read_bank' then
   co:=upper(btrim(coalesce(p_input->>'country',cfg.country,'GB')));
   enabled:=p_action='save_bank';
   nm:=nullif(btrim(p_input->>'bank_name'),'');recipient:=nullif(btrim(p_input->>'recipient_name'),'');
   acct:=nullif(btrim(p_input->>'account'),'');rout:=nullif(btrim(p_input->>'routing'),'');
   sw:=nullif(btrim(p_input->>'swift'),'');instructions:=nullif(btrim(p_input->>'instructions'),'');
   if enabled and (co !~ '^[A-Z]{2}$' or co is null or nm is null or recipient is null or acct is null
      or length(nm)>120 or length(recipient)>120 or length(acct)>64 or length(rout)>64 or length(sw)>20 or length(instructions)>500)
   then raise exception 'Enter valid bank, account holder and account details' using errcode='22023';end if;
   if enabled and co='GB' and curr='GBP' then
    rout:=regexp_replace(rout,'[ -]','','g');acct:=regexp_replace(acct,'[ ]','','g');
    if rout is null or rout !~ '^[0-9]{6}$' or acct !~ '^[0-9]{8}$' then raise exception 'Enter a six-digit UK sort code and an eight-digit account number' using errcode='22023';end if;
   elsif enabled and co='US' and curr='USD' then
    rout:=regexp_replace(rout,'[ -]','','g');
    if rout is null or rout !~ '^[0-9]{9}$' then raise exception 'Enter a nine-digit US routing number' using errcode='22023';end if;
   end if;
   insert into schools_private.school_billing_bank_accounts(school_id,currency,enabled,country,bank_name,recipient_name,account,routing,swift,instructions)
   values(p_school,curr,enabled,co,nm,recipient,acct,rout,sw,instructions)
   on conflict(school_id,currency) do update set enabled=excluded.enabled,country=excluded.country,bank_name=excluded.bank_name,
    recipient_name=excluded.recipient_name,account=excluded.account,routing=excluded.routing,swift=excluded.swift,instructions=excluded.instructions;
   perform schools_private.log_write(p_school,case when enabled then 'fee.bank_profile.save' else 'fee.bank_profile.disable' end,p_school);
  end if;
  return jsonb_build_object('bank',schools_private.get_invoice_bank(p_school,curr),'currency',curr,'country',cfg.country);
 end if;
 return jsonb_build_object('country',cfg.country,'currency',curr,'issuer_name',coalesce(cfg.issuer_name,school_name),'issuer_address',cfg.issuer_address,
  'bank_verified',(select auth.jwt()->>'aal')='aal2');
end $$;
revoke all on function schools_private.school_billing_settings(uuid,text,jsonb) from public,anon,authenticated;
grant execute on function schools_private.school_billing_settings(uuid,text,jsonb) to authenticated;
create function public.schools_billing_settings(p_school_id uuid,p_action text,p_input jsonb default '{}'::jsonb)
returns jsonb language sql security invoker set search_path='' as $$
 select schools_private.school_billing_settings(p_school_id,p_action,p_input)
$$;
revoke all on function public.schools_billing_settings(uuid,text,jsonb) from public,anon,authenticated;
grant execute on function public.schools_billing_settings(uuid,text,jsonb) to authenticated;

create function schools_private.fee_invoice_document(p_school uuid,p_invoice uuid)
returns jsonb language plpgsql security definer set search_path='' as $$
declare v record; ref text; bank jsonb; extras jsonb;
begin
 select i.*,s.name school_name,b.country,b.issuer_name,b.issuer_address,st.display_name student_name,st.student_number,c.name class_name
 into v
 from public.school_fee_balances i join public.schools s on s.id=i.school_id
 join public.school_students st on st.school_id=i.school_id and st.id=i.student_id
 left join public.school_classes c on c.school_id=i.school_id and c.id=coalesce(i.billed_class_id,st.class_id)
 left join schools_private.school_billing_profiles b on b.school_id=i.school_id
 where i.school_id=p_school and i.id=p_invoice and schools_private.can_read_fee(i.school_id,i.student_id);
 if not found then raise exception 'Invoice unavailable' using errcode='42501';end if;
 select x.reference into ref from schools_private.fee_bank_references x where x.school_id=p_school and x.invoice_id=p_invoice;
 if not found then
  insert into schools_private.fee_bank_references(school_id,invoice_id) values(p_school,p_invoice) on conflict (school_id,invoice_id) do nothing;
  select x.reference into strict ref from schools_private.fee_bank_references x where x.school_id=p_school and x.invoice_id=p_invoice;
 end if;
 if v.outstanding_minor>0 then bank:=schools_private.get_invoice_bank(p_school,v.currency);end if;
 select coalesce(jsonb_agg(jsonb_build_object('label',x.label,'amount_minor',x.amount_minor) order by x.id),'[]') into extras
  from public.school_fee_additions x where x.school_id=p_school and x.invoice_id=p_invoice;
 return jsonb_build_object('invoice_id',v.id,'reference',ref,'currency',v.currency,'minor_digits',v.minor_digits,
  'label',v.label,'amount_minor',v.amount_minor,'paid_minor',v.paid_minor,'outstanding_minor',v.outstanding_minor,
  'tuition_minor',v.tuition_minor,'extras',extras,'billing_month',v.billing_month,'issued_at',v.created_at,'due_date',v.due_date,
  'student_name',v.student_name,'student_number',v.student_number,'class_name',v.class_name,
  'issuer_name',coalesce(v.issuer_name,v.school_name),'issuer_address',v.issuer_address,'country',v.country,'bank',bank);
end $$;
revoke all on function schools_private.fee_invoice_document(uuid,uuid) from public,anon,authenticated;
grant execute on function schools_private.fee_invoice_document(uuid,uuid) to authenticated;
create function public.schools_fee_invoice_document(p_school_id uuid,p_invoice_id uuid)
returns jsonb language sql security invoker set search_path='' as $$
 select schools_private.fee_invoice_document(p_school_id,p_invoice_id)
$$;
revoke all on function public.schools_fee_invoice_document(uuid,uuid) from public,anon,authenticated;
grant execute on function public.schools_fee_invoice_document(uuid,uuid) to authenticated;
commit;
