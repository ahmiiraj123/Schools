begin;

create table schools_private.fee_bank_settings (
  school_id uuid primary key references public.schools(id),
  recipient_name text not null check (char_length(recipient_name) between 1 and 120 and recipient_name !~ '[[:cntrl:]]'),
  sort_code text not null check (sort_code ~ '^[0-9]{6}$'),
  account_number text not null check (account_number ~ '^[0-9]{8}$'),
  instructions text check (char_length(instructions) between 1 and 500),
  updated_at timestamptz not null default now()
);

create sequence schools_private.fee_bank_reference_seq maxvalue 999999999999999 no cycle;
create table schools_private.fee_bank_references (
  school_id uuid not null,
  invoice_id uuid not null,
  reference text not null unique default ('SCH' || lpad(nextval('schools_private.fee_bank_reference_seq'::regclass)::text,15,'0')),
  primary key (school_id,invoice_id),
  foreign key (school_id,invoice_id) references public.school_fee_invoices(school_id,id)
);
alter sequence schools_private.fee_bank_reference_seq owned by schools_private.fee_bank_references.reference;
alter table schools_private.fee_bank_settings enable row level security;
alter table schools_private.fee_bank_references enable row level security;
revoke all on table schools_private.fee_bank_settings,schools_private.fee_bank_references from public,anon,authenticated,service_role;
revoke all on sequence schools_private.fee_bank_reference_seq from public,anon,authenticated,service_role;

create function public.schools_get_bank_payment_settings(p_school_id uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare settings record;
begin
  if (select auth.jwt()->>'aal') is distinct from 'aal2'
     or not coalesce(schools_private.has_role(p_school_id,array['owner']::public.school_role[]),false) then
    raise exception 'School owner verification required' using errcode='42501';
  end if;
  select b.* into settings from schools_private.fee_bank_settings b where b.school_id=p_school_id;
  return jsonb_build_object('configured',found,'recipient_name',settings.recipient_name,
    'sort_code',settings.sort_code,'account_number',settings.account_number,'instructions',settings.instructions);
end $$;

create function public.schools_save_bank_payment_settings(p_school_id uuid,p_recipient_name text,
    p_sort_code text,p_account_number text,p_instructions text)
returns jsonb language plpgsql security definer set search_path='' as $$
declare recipient text := nullif(btrim(p_recipient_name),'');
        sort text := replace(replace(btrim(p_sort_code),' ',''),'-','');
        account text := btrim(p_account_number);
        note text := nullif(btrim(p_instructions),'');
begin
  if (select auth.jwt()->>'aal') is distinct from 'aal2'
     or not coalesce(schools_private.has_role(p_school_id,array['owner']::public.school_role[]),false) then
    raise exception 'School owner verification required' using errcode='42501';
  end if;
  if p_recipient_name is null and p_sort_code is null and p_account_number is null and p_instructions is null then
    delete from schools_private.fee_bank_settings b where b.school_id=p_school_id;
    if found then perform schools_private.log_write(p_school_id,'fee.bank.disable',p_school_id); end if;
  else
    if recipient is null or char_length(recipient)>120 or recipient ~ '[[:cntrl:]]'
        or sort is null or sort !~ '^[0-9]{6}$' or account is null or account !~ '^[0-9]{8}$'
        or char_length(note)>500 then
      raise exception 'Invalid UK bank instructions' using errcode='22023';
    end if;
    insert into schools_private.fee_bank_settings as b
      (school_id,recipient_name,sort_code,account_number,instructions)
      values (p_school_id,recipient,sort,account,note)
      on conflict (school_id) do update set recipient_name=excluded.recipient_name,
        sort_code=excluded.sort_code,account_number=excluded.account_number,instructions=excluded.instructions,updated_at=now()
      where (b.recipient_name,b.sort_code,b.account_number,b.instructions) is distinct from
        (excluded.recipient_name,excluded.sort_code,excluded.account_number,excluded.instructions);
    if found then perform schools_private.log_write(p_school_id,'fee.bank.save',p_school_id); end if;
  end if;
  return public.schools_get_bank_payment_settings(p_school_id);
end $$;

create function public.schools_get_bank_payment_slip(p_school_id uuid,p_invoice_id uuid)
returns jsonb language plpgsql security definer set search_path='' as $$
declare invoice record;
        bank record;
        short_ref text;
        enabled boolean := false;
begin
  select v.id,v.label,v.currency,v.outstanding_minor,v.due_date,s.name as school_name into invoice
  from public.school_fee_balances v inner join public.schools s on s.id=v.school_id
  where v.school_id=p_school_id and v.id=p_invoice_id
    and schools_private.can_read_fee(v.school_id,v.student_id);
  if not found then
    raise exception 'Invoice unavailable' using errcode='42501';
  end if;
  select b.* into bank from schools_private.fee_bank_settings b
    where b.school_id=p_school_id and invoice.currency='GBP' and invoice.outstanding_minor>0;
  enabled := found;
  if enabled then
    select r.reference into short_ref from schools_private.fee_bank_references r
      where r.school_id=p_school_id and r.invoice_id=p_invoice_id;
    if not found then
      insert into schools_private.fee_bank_references(school_id,invoice_id)
        values(p_school_id,p_invoice_id) on conflict (school_id,invoice_id) do nothing;
      select r.reference into strict short_ref from schools_private.fee_bank_references r
        where r.school_id=p_school_id and r.invoice_id=p_invoice_id;
    end if;
  end if;
  return jsonb_build_object('school_name',invoice.school_name,'invoice_id',invoice.id,
    'invoice_label',invoice.label,'reference',short_ref,'outstanding_minor',invoice.outstanding_minor,
    'currency',invoice.currency,'due_date',invoice.due_date,'configured',enabled,
    'recipient_name',bank.recipient_name,'sort_code',bank.sort_code,'account_number',bank.account_number,
    'instructions',bank.instructions);
end $$;

revoke all on function public.schools_get_bank_payment_settings(uuid) from public,anon,authenticated,service_role;
revoke all on function public.schools_save_bank_payment_settings(uuid,text,text,text,text) from public,anon,authenticated,service_role;
revoke all on function public.schools_get_bank_payment_slip(uuid,uuid) from public,anon,authenticated,service_role;
grant execute on function public.schools_get_bank_payment_settings(uuid) to authenticated;
grant execute on function public.schools_save_bank_payment_settings(uuid,text,text,text,text) to authenticated;
grant execute on function public.schools_get_bank_payment_slip(uuid,uuid) to authenticated;
commit;
