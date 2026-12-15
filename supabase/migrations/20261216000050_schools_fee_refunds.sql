begin;
alter table public.school_fee_payments add unique(school_id,invoice_id,id);
create table public.school_fee_refunds(
 school_id uuid not null,id uuid not null default gen_random_uuid(),invoice_id uuid not null,payment_id uuid not null,
 amount_minor bigint not null check(amount_minor between 1 and 1000000000000),
 reason text not null check(char_length(trim(reason)) between 1 and 160),
 request_id uuid not null, refund_reference uuid not null unique default gen_random_uuid(),
 recorded_at timestamptz not null default now(),
 primary key(school_id,id),unique(school_id,request_id),
 foreign key(school_id,invoice_id,payment_id) references public.school_fee_payments(school_id,invoice_id,id));
create index school_fee_refunds_invoice on public.school_fee_refunds(school_id,invoice_id,payment_id);
alter table public.school_fee_refunds enable row level security;
revoke all on public.school_fee_refunds from public,anon,authenticated;
grant select on public.school_fee_refunds to authenticated;
create policy school_fee_refund_read on public.school_fee_refunds for select to authenticated using
 (exists(select 1 from public.school_fee_invoices i where i.school_id=school_fee_refunds.school_id and i.id=school_fee_refunds.invoice_id));
create or replace view public.school_fee_balances with (security_invoker=true) as
 select i.school_id,i.id,i.student_id,i.label,i.currency,i.amount_minor,i.due_date,i.created_at,
 (coalesce(p.paid,0)-coalesce(r.refunded,0))::bigint as paid_minor,
 (i.amount_minor-coalesce(p.paid,0)+coalesce(r.refunded,0))::bigint as outstanding_minor,
 coalesce(r.refunded,0)::bigint as refunded_minor
 from public.school_fee_invoices i
 left join lateral (select sum(x.amount_minor) as paid from public.school_fee_payments x where x.school_id=i.school_id and x.invoice_id=i.id) p on true
 left join lateral (select sum(x.amount_minor) as refunded from public.school_fee_refunds x where x.school_id=i.school_id and x.invoice_id=i.id) r on true;
create or replace function public.schools_record_fee_payment(p_school_id uuid,p_invoice_id uuid,p_amount_minor bigint,p_method text,p_request_id uuid)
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
 v_paid := v_paid-(select coalesce(sum(r.amount_minor),0) from public.school_fee_refunds r where r.school_id=p_school_id and r.invoice_id=p_invoice_id);
 if p_amount_minor > v_invoice.amount_minor-v_paid then raise exception 'Payment exceeds outstanding balance' using errcode='22023'; end if;
 insert into public.school_fee_payments(school_id,invoice_id,amount_minor,method,request_id)
 values(p_school_id,p_invoice_id,p_amount_minor,p_method,p_request_id) returning * into v_payment;
 return v_payment.receipt_reference;
 end $$;

create function public.schools_record_fee_refund(p_school_id uuid,p_payment_id uuid,p_amount_minor bigint,p_reason text,p_request_id uuid)
returns uuid language plpgsql security definer set search_path='' as $$
declare v_payment public.school_fee_payments; v_refund public.school_fee_refunds; v_reason text:=trim(p_reason); v_total numeric;
begin
 if not schools_private.has_role(p_school_id,array['owner','administrator','accountant']::public.school_role[]) then raise exception 'Finance access denied' using errcode='42501'; end if;
 if p_amount_minor is null or p_amount_minor<1 or p_request_id is null or v_reason is null or char_length(v_reason) not between 1 and 160 then raise exception 'Invalid refund record' using errcode='22023'; end if;
 perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(p_school_id::text || ':schools-fee-refund:' || p_request_id::text,0));
 select * into v_refund from public.school_fee_refunds where school_id=p_school_id and request_id=p_request_id;
 if found then
  if (v_refund.payment_id,v_refund.amount_minor,v_refund.reason) is distinct from (p_payment_id,p_amount_minor,v_reason)
  then raise exception 'Request already used with different data' using errcode='22023'; end if;
  return v_refund.refund_reference;
 end if;
 select * into v_payment from public.school_fee_payments where school_id=p_school_id and id=p_payment_id;
 if not found then raise exception 'Payment not found' using errcode='22023'; end if;
 perform 1 from public.school_fee_invoices where school_id=p_school_id and id=v_payment.invoice_id for update;
 select coalesce(sum(amount_minor),0) into v_total from public.school_fee_refunds where school_id=p_school_id and invoice_id=v_payment.invoice_id and payment_id=p_payment_id;
 if p_amount_minor>v_payment.amount_minor-v_total then raise exception 'Refund exceeds amount remaining on payment' using errcode='22023'; end if;
 insert into public.school_fee_refunds(school_id,invoice_id,payment_id,amount_minor,reason,request_id)
 values(p_school_id,v_payment.invoice_id,p_payment_id,p_amount_minor,v_reason,p_request_id) returning * into v_refund;
 perform schools_private.log_write(p_school_id,'fee.refund_recorded',v_refund.id);
 return v_refund.refund_reference;
end $$;
revoke all on function public.schools_record_fee_refund(uuid,uuid,bigint,text,uuid) from public,anon,authenticated;
grant execute on function public.schools_record_fee_refund(uuid,uuid,bigint,text,uuid) to authenticated;
commit;
