begin;
create table public.school_class_monthly_fees(
 school_id uuid not null,class_id uuid not null,starts_month date not null check(extract(day from starts_month)=1),
 amount_minor bigint not null check(amount_minor between 0 and 1000000000),
 currency text not null default 'GBP' check(currency in ('GBP','PKR')),
 updated_at timestamptz not null default statement_timestamp(),
 primary key(school_id,class_id,starts_month), foreign key(school_id,class_id) references public.school_classes(school_id,id)
);
alter table public.school_fee_invoices
 add column billing_month date check(extract(day from billing_month)=1),
 add column billed_class_id uuid,
 add column tuition_minor bigint check(tuition_minor>0 and tuition_minor<=amount_minor),
 add constraint automatic_fee_invoice_fields check ((billing_month is null and billed_class_id is null and tuition_minor is null) or (billing_month is not null and billed_class_id is not null and tuition_minor is not null)),
 add foreign key(school_id,billed_class_id) references public.school_classes(school_id,id);
create unique index fee_one_month_per_student on public.school_fee_invoices(school_id,student_id,billing_month) where billing_month is not null;
create index fee_month_listing on public.school_fee_invoices(school_id,billing_month desc,id) where billing_month is not null;
create table public.school_fee_additions(
 school_id uuid not null,id uuid not null default gen_random_uuid(),student_id uuid not null,
 label text not null check(length(btrim(label)) between 1 and 120),
 kind text not null check(kind in ('fine','expense')),
 currency text not null default 'GBP' check(currency in ('GBP','PKR')),
 amount_minor bigint not null check(amount_minor between 1 and 1000000000),
 target_month date not null check(extract(day from target_month)=1),
 request_id uuid not null,invoice_id uuid,
 primary key(school_id,id),unique(school_id,request_id),
 foreign key(school_id,student_id) references public.school_students(school_id,id),
 foreign key(school_id,invoice_id) references public.school_fee_invoices(school_id,id)
);
create index fee_pending_additions on public.school_fee_additions(school_id,student_id,target_month) where invoice_id is null;
alter table public.school_class_monthly_fees enable row level security;
alter table public.school_fee_additions enable row level security;
revoke all on public.school_class_monthly_fees,public.school_fee_additions from public,anon,authenticated;
grant select on public.school_class_monthly_fees,public.school_fee_additions to authenticated;
create policy monthly_class_fee_read on public.school_class_monthly_fees for select to authenticated using (
 schools_private.has_role(school_id,array['owner','administrator','accountant']::public.school_role[])
);
create policy fee_addition_read on public.school_fee_additions for select to authenticated using (
 schools_private.has_role(school_id,array['owner','administrator','accountant']::public.school_role[])
 or(invoice_id is not null and schools_private.can_read_fee(school_id,student_id))
);
create or replace function schools_private.can_read_fee(p_school uuid,p_student uuid)
returns boolean language sql stable security definer set search_path='' as $$
 select schools_private.has_role(p_school,array['owner','administrator','accountant']::public.school_role[])
 or (schools_private.has_role(p_school,array['parent']::public.school_role[]) and exists(
  select from schools_private.guardians g where g.school_id=p_school and g.student_id=p_student and g.guardian_user_id=(select auth.uid())))
 or (schools_private.has_role(p_school,array['student']::public.school_role[]) and exists(
  select from public.school_students st where st.school_id=p_school and st.id=p_student and st.user_id=(select auth.uid())))
$$;
create or replace view public.school_fee_balances with (security_invoker=true) as
 select i.school_id,i.id,i.student_id,i.label,i.currency,i.amount_minor,i.due_date,i.created_at,
 (coalesce(p.paid,0)-coalesce(r.refunded,0))::bigint as paid_minor,
 (i.amount_minor-coalesce(p.paid,0)+coalesce(r.refunded,0))::bigint as outstanding_minor,
 coalesce(r.refunded,0)::bigint as refunded_minor,i.billing_month,i.billed_class_id,i.tuition_minor
 from public.school_fee_invoices i
 left join lateral (select sum(x.amount_minor) paid from public.school_fee_payments x where x.school_id=i.school_id and x.invoice_id=i.id) p on true
 left join lateral (select sum(x.amount_minor) refunded from public.school_fee_refunds x where x.school_id=i.school_id and x.invoice_id=i.id) r on true;

create function schools_private.generate_monthly_class_fees(p_school uuid,p_local_day date)
returns integer language plpgsql security definer set search_path='' as $$
declare month_start date:=date_trunc('month',p_local_day)::date; n int;
begin
 if not exists(select from public.schools where id=p_school and status='active') then return 0;end if;
 perform pg_advisory_xact_lock(hashtextextended(p_school::text||':monthly-fees',0));
 with due as materialized (
  select st.id student_id,c.id class_id,rate.amount_minor tuition,rate.currency,
   coalesce(extra.total,0)::bigint additions
  from public.school_students st join public.school_classes c on c.school_id=st.school_id and c.id=st.class_id
  cross join lateral (select f.amount_minor,f.currency from public.school_class_monthly_fees f
   where f.school_id=c.school_id and f.class_id=c.id and f.starts_month<=month_start order by f.starts_month desc limit 1) rate
  left join lateral (select sum(x.amount_minor) total from public.school_fee_additions x
   where x.school_id=p_school and x.student_id=st.id and x.currency=rate.currency
    and x.target_month<=month_start and x.invoice_id is null) extra on true
  where st.school_id=p_school and rate.amount_minor>0
   and rate.amount_minor+coalesce(extra.total,0)<=1000000000000
   and not exists(select from public.school_fee_invoices i where i.school_id=st.school_id and i.student_id=st.id and i.billing_month=month_start)
 ), ins as (
  insert into public.school_fee_invoices(school_id,student_id,label,currency,amount_minor,due_date,request_id,billing_month,billed_class_id,tuition_minor)
  select p_school,d.student_id,'Monthly tuition · '||to_char(month_start,'YYYY-MM'),d.currency,d.tuition+d.additions,
   (month_start+interval '1 month - 1 day')::date,gen_random_uuid(),month_start,d.class_id,d.tuition from due d
  on conflict(school_id,student_id,billing_month) where billing_month is not null do nothing
  returning id,student_id,currency
 ), matched as (
  update public.school_fee_additions x set invoice_id=ins.id from ins
  where x.school_id=p_school and x.student_id=ins.student_id and x.currency=ins.currency and x.target_month<=month_start and x.invoice_id is null
  returning x.id
 )
 select count(*) into n from ins;
 return n;
end $$;
revoke all on function schools_private.generate_monthly_class_fees(uuid,date) from public,anon,authenticated;

create function schools_private.set_monthly_class_fee(p_school uuid,p_class uuid,p_month date,p_amount_minor bigint)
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
 if fee_currency not in ('GBP','PKR') then raise exception 'Automatic class fees support GBP and PKR' using errcode='22023';end if;
 insert into public.school_class_monthly_fees(school_id,class_id,starts_month,amount_minor,currency)
 values(p_school,p_class,p_month,p_amount_minor,fee_currency)
 on conflict(school_id,class_id,starts_month) do update set amount_minor=excluded.amount_minor,currency=excluded.currency,updated_at=statement_timestamp();
 if p_month=date_trunc('month',today)::date then return schools_private.generate_monthly_class_fees(p_school,today);end if;
 return 0;
end $$;
create function public.schools_set_monthly_class_fee(p_school_id uuid,p_class_id uuid,p_month date,p_amount_minor bigint)
returns integer language sql security invoker set search_path='' as $$
 select schools_private.set_monthly_class_fee(p_school_id,p_class_id,p_month,p_amount_minor)
$$;
revoke all on function schools_private.set_monthly_class_fee(uuid,uuid,date,bigint),public.schools_set_monthly_class_fee(uuid,uuid,date,bigint) from public,anon,authenticated;
grant execute on function schools_private.set_monthly_class_fee(uuid,uuid,date,bigint),public.schools_set_monthly_class_fee(uuid,uuid,date,bigint) to authenticated;

create function schools_private.add_next_month_fee(p_school uuid,p_student uuid,p_kind text,p_label text,p_minor bigint,p_request uuid,p_branch uuid)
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
 if fee_currency not in ('GBP','PKR') then raise exception 'Automatic class fees support GBP and PKR' using errcode='22023';end if;
 insert into public.school_fee_additions(school_id,student_id,kind,label,amount_minor,target_month,request_id,currency)
 values(p_school,p_student,p_kind,btrim(p_label),p_minor,target,p_request,fee_currency) on conflict(school_id,request_id) do nothing;
 select * into strict existing from public.school_fee_additions where school_id=p_school and request_id=p_request;
 if (existing.student_id,existing.kind,existing.label,existing.amount_minor) is distinct from (p_student,p_kind,btrim(p_label),p_minor) then
  raise exception 'Request already used with different details' using errcode='22023';end if;
 return existing.id;
end $$;
create function public.schools_add_next_month_fee(p_school_id uuid,p_student_id uuid,p_kind text,p_label text,p_amount_minor bigint,p_request_id uuid,p_branch_id uuid default null)
returns uuid language sql security invoker set search_path='' as $$
 select schools_private.add_next_month_fee(p_school_id,p_student_id,p_kind,p_label,p_amount_minor,p_request_id,p_branch_id)
$$;
revoke all on function schools_private.add_next_month_fee(uuid,uuid,text,text,bigint,uuid,uuid),public.schools_add_next_month_fee(uuid,uuid,text,text,bigint,uuid,uuid) from public,anon,authenticated;
grant execute on function schools_private.add_next_month_fee(uuid,uuid,text,text,bigint,uuid,uuid),public.schools_add_next_month_fee(uuid,uuid,text,text,bigint,uuid,uuid) to authenticated;

create function schools_private.monthly_fee_student_name(p_school uuid,p_student uuid)
returns text language sql stable security definer set search_path='' as $$
 select st.display_name from public.school_students st where st.school_id=p_school and st.id=p_student
 and schools_private.can_read_fee(p_school,p_student)
$$;
revoke all on function schools_private.monthly_fee_student_name(uuid,uuid) from public,anon,authenticated;
grant execute on function schools_private.monthly_fee_student_name(uuid,uuid) to authenticated;

create function public.schools_monthly_fee_report(p_school_id uuid,p_branch_id uuid,p_month date,p_status text,p_limit int default 51,p_offset int default 0)
returns jsonb language sql stable security invoker set search_path='' as $$
 with eligible as (
  select v.*,schools_private.monthly_fee_student_name(v.school_id,v.student_id) student_name,c.name class_name,
   case when v.outstanding_minor=0 then 'paid' when v.paid_minor>0 then 'part-paid' else 'unpaid' end state
  from public.school_fee_balances v
  left join public.school_classes c on c.school_id=v.school_id and c.id=v.billed_class_id
  where v.school_id=p_school_id and v.billing_month is not null
    and (p_month is null or v.billing_month=p_month) and (p_branch_id is null or c.branch_id=p_branch_id)
 ), page as (
  select * from eligible where p_status='all' or p_status=state
  order by billing_month desc,student_name nulls last,id
  limit least(greatest(coalesce(p_limit,51),1),51) offset greatest(coalesce(p_offset,0),0)
 ), result as (
  select p.*,
   coalesce((select jsonb_agg(jsonb_build_object('method',x.method,'amount_minor',x.amount_minor,'date',x.recorded_at) order by x.recorded_at,x.id)
    from public.school_fee_payments x where x.school_id=p.school_id and x.invoice_id=p.id),'[]') payments,
   coalesce((select jsonb_agg(jsonb_build_object('kind',x.kind,'label',x.label,'amount_minor',x.amount_minor) order by x.id)
    from public.school_fee_additions x where x.school_id=p.school_id and x.invoice_id=p.id),'[]') additions
  from page p
 )
 select coalesce(jsonb_agg(to_jsonb(r) order by billing_month desc,student_name nulls last,id),'[]') from result r
$$;
revoke all on function public.schools_monthly_fee_report(uuid,uuid,date,text,int,int) from public,anon,authenticated;
grant execute on function public.schools_monthly_fee_report(uuid,uuid,date,text,int,int) to authenticated;

create function schools_private.run_monthly_class_fees()
returns void language plpgsql security definer set search_path='' as $$
declare sid uuid;
begin
 for sid in select distinct f.school_id from public.school_class_monthly_fees f loop
  begin
   perform schools_private.generate_monthly_class_fees(sid,(statement_timestamp() at time zone schools_private.planning_zone(sid))::date);
  exception when others then
   raise warning 'Monthly class fee run could not finish for school %: %',sid,SQLSTATE;
  end;
 end loop;
end $$;
revoke all on function schools_private.run_monthly_class_fees() from public,anon,authenticated;
do $$
begin
 if to_regclass('cron.job') is not null then
  perform cron.schedule('schools-monthly-class-fees','*/15 * * * *','select schools_private.run_monthly_class_fees()');
 end if;
end $$;
commit;
