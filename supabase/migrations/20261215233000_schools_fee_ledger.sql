
begin;
create table public.school_fee_invoices(
 school_id uuid not null, id uuid not null default gen_random_uuid(), student_id uuid not null,
 label text not null check(length(trim(label)) between 1 and 160),
 currency text not null check(currency ~ '^[A-Z]{3}$'), amount_minor bigint not null check(amount_minor between 1 and 1000000000000),
 due_date date not null, request_id uuid not null, created_at timestamptz not null default now(),
 primary key(school_id,id), unique(school_id,request_id),
 foreign key(school_id,student_id) references public.school_students(school_id,id)
);
create index school_fee_invoices_student_idx on public.school_fee_invoices(school_id,student_id,due_date);
create table public.school_fee_payments(
 school_id uuid not null, id uuid not null default gen_random_uuid(), invoice_id uuid not null,
 amount_minor bigint not null check(amount_minor between 1 and 1000000000000),
 method text not null check(method in ('cash','bank_transfer','card_external')), request_id uuid not null,
 receipt_reference uuid not null unique default gen_random_uuid(),
 recorded_at timestamptz not null default now(),
 primary key(school_id,id), unique(school_id,request_id),
 foreign key(school_id,invoice_id) references public.school_fee_invoices(school_id,id)
);
create index school_fee_payments_invoice_idx on public.school_fee_payments(school_id,invoice_id);
alter table public.school_fee_invoices enable row level security;
alter table public.school_fee_payments enable row level security;
revoke all on public.school_fee_invoices,public.school_fee_payments from public,anon,authenticated;
grant select on public.school_fee_invoices,public.school_fee_payments to authenticated;
create function schools_private.can_read_fee(p_school uuid,p_student uuid) returns boolean
language sql stable security definer set search_path='' as $$
 select schools_private.has_role(p_school,array['owner','administrator','accountant']::public.school_role[])
 or (schools_private.has_role(p_school,array['parent']::public.school_role[]) and exists(
 select 1 from schools_private.guardians g where g.school_id=p_school and g.student_id=p_student and g.guardian_user_id=(select auth.uid())));
$$;
revoke all on function schools_private.can_read_fee(uuid,uuid) from public,anon,authenticated;
grant execute on function schools_private.can_read_fee(uuid,uuid) to authenticated;
create policy school_fee_invoice_read on public.school_fee_invoices for select to authenticated
 using (schools_private.can_read_fee(school_id,student_id));
create policy school_fee_payment_read on public.school_fee_payments for select to authenticated
 using (exists(select 1 from public.school_fee_invoices i where i.school_id=school_fee_payments.school_id and i.id=school_fee_payments.invoice_id));
create view public.school_fee_balances with (security_invoker=true) as
 select i.school_id,i.id,i.student_id,i.label,i.currency,i.amount_minor,i.due_date,i.created_at,
 coalesce(p.paid,0)::bigint as paid_minor,(i.amount_minor-coalesce(p.paid,0))::bigint as outstanding_minor
 from public.school_fee_invoices i left join lateral (select sum(x.amount_minor) as paid from public.school_fee_payments x where x.school_id=i.school_id and x.invoice_id=i.id) p on true;
revoke all on public.school_fee_balances from public,anon,authenticated;
grant select on public.school_fee_balances to authenticated;
create function public.schools_issue_fee(p_school_id uuid,p_student_id uuid,p_label text,p_currency text,p_amount_minor bigint,p_due_date date,p_request_id uuid)
 returns uuid language plpgsql security definer set search_path='' as $$
 declare v_row public.school_fee_invoices; v_label text := trim(p_label);
 begin
 if not schools_private.has_role(p_school_id,array['owner','administrator','accountant']::public.school_role[]) then raise exception 'Finance access denied' using errcode='42501'; end if;
 insert into public.school_fee_invoices(school_id,student_id,label,currency,amount_minor,due_date,request_id)
 values(p_school_id,p_student_id,v_label,p_currency,p_amount_minor,p_due_date,p_request_id)
 on conflict(school_id,request_id) do nothing;
 select * into strict v_row from public.school_fee_invoices i where i.school_id=p_school_id and i.request_id=p_request_id;
 if (v_row.student_id,v_row.label,v_row.currency,v_row.amount_minor,v_row.due_date) is distinct from
 (p_student_id,v_label,p_currency,p_amount_minor,p_due_date) then raise exception 'Request already used with different data' using errcode='22023'; end if;
 return v_row.id;
 end $$;
create function public.schools_record_fee_payment(p_school_id uuid,p_invoice_id uuid,p_amount_minor bigint,p_method text,p_request_id uuid)
 returns uuid language plpgsql security definer set search_path='' as $$
 declare v_invoice public.school_fee_invoices; v_payment public.school_fee_payments; v_paid numeric;
 begin
 if not schools_private.has_role(p_school_id,array['owner','administrator','accountant']::public.school_role[]) then raise exception 'Finance access denied' using errcode='42501'; end if;
 if p_amount_minor is null or p_amount_minor < 1 or p_request_id is null then raise exception 'Invalid payment' using errcode='22023'; end if;
 perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(p_school_id::text || ':schools-fee-payment:' || p_request_id::text,0));
 select * into v_payment from public.school_fee_payments p where p.school_id=p_school_id and p.request_id=p_request_id;
 if found then
 if (v_payment.invoice_id,v_payment.amount_minor,v_payment.method) is distinct from (p_invoice_id,p_amount_minor,p_method) then raise exception 'Request already used with different data' using errcode='22023'; end if;
 return v_payment.receipt_reference;
 end if;
 select * into v_invoice from public.school_fee_invoices i where i.school_id=p_school_id and i.id=p_invoice_id for update;
 if not found then raise exception 'Invoice not found' using errcode='22023'; end if;
 select coalesce(sum(p.amount_minor),0) into v_paid from public.school_fee_payments p where p.school_id=p_school_id and p.invoice_id=p_invoice_id;
 if p_amount_minor > v_invoice.amount_minor-v_paid then raise exception 'Payment exceeds outstanding balance' using errcode='22023'; end if;
 insert into public.school_fee_payments(school_id,invoice_id,amount_minor,method,request_id)
 values(p_school_id,p_invoice_id,p_amount_minor,p_method,p_request_id) returning * into v_payment;
 return v_payment.receipt_reference;
 end $$;
revoke all on function public.schools_issue_fee(uuid,uuid,text,text,bigint,date,uuid),public.schools_record_fee_payment(uuid,uuid,bigint,text,uuid) from public,anon,authenticated;
grant execute on function public.schools_issue_fee(uuid,uuid,text,text,bigint,date,uuid),public.schools_record_fee_payment(uuid,uuid,bigint,text,uuid) to authenticated;
commit;
