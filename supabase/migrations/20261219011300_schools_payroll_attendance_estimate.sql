begin;
-- Exclude unverified activity from the live estimate, not from the salary contract or stored bills.
create function schools_private.monthly_attendance_preview(snapshot jsonb)
returns jsonb language sql immutable set search_path='' as $$
select case when snapshot->>'basis'='monthly' and not (snapshot?'issue')
 and jsonb_typeof(snapshot->'daily')='array' then (
 with days as (
  select ord, case when v->>'status' in ('unrecorded','clock_in_open')
   then v||jsonb_build_object('gross_minor',0,'deduction_minor',0,'net_minor',0,'pending_attendance',true)
   else v end as val
  from jsonb_array_elements(snapshot->'daily') with ordinality as j(v,ord)
 )
 select snapshot||jsonb_build_object('gross_minor',coalesce(sum((val->>'gross_minor')::numeric),0),
  'deduction_minor',coalesce(sum((val->>'deduction_minor')::numeric),0),
  'net_minor',coalesce(sum((val->>'net_minor')::numeric),0),
  'daily',coalesce(jsonb_agg(val order by ord),'[]'::jsonb))
 from days
) else snapshot end
$$;
revoke all on function schools_private.monthly_attendance_preview(jsonb) from public,anon,authenticated,service_role;

create or replace function schools_private.monthly_salary_action(s uuid, action text, input jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare me uuid:=auth.uid(); manager boolean; approver boolean; localday date; zone text; mon date; current_month date;
 person uuid; bill schools_private.monthly_salary_bills%rowtype; cfg schools_private.monthly_payroll_settings%rowtype; result jsonb;
 amount bigint; reason text; extra numeric; snap jsonb; off integer; lim integer:=50; pending boolean;
begin
 if me is null or not exists(select from public.school_memberships m where m.school_id=s and m.user_id=me and m.active and m.role not in ('student','parent')) then
 raise exception 'Payroll access denied' using errcode='42501';end if;
 manager:=coalesce(schools_private.payroll_manager(s),false);
 approver:=coalesce(schools_private.has_role(s,array['owner','administrator','accountant']::public.school_role[]),false);
 select timezone into zone from public.school_settings where school_id=s;
 if zone is null or not exists(select from pg_catalog.pg_timezone_names where name=zone) then zone:='UTC';end if;
 localday:=(now() at time zone zone)::date; current_month:=date_trunc('month',localday)::date;
 select * into cfg from schools_private.monthly_payroll_settings where school_id=s;
 if action='settings' then
  if input?'generation_day' then
   if not approver then raise exception 'Settings access denied' using errcode='42501';end if;
   insert into schools_private.monthly_payroll_settings(school_id,generation_day,first_month)
    values(s,(input->>'generation_day')::int,current_month) on conflict(school_id) do update set generation_day=excluded.generation_day,updated_at=now() returning * into cfg;
  end if;
  return jsonb_build_object('generation_day',coalesce(cfg.generation_day,1),'current_month',current_month,'today',localday,'first_month',coalesce(cfg.first_month,current_month),'can_edit',approver);
 end if;
 mon:=coalesce((input->>'month')::date,current_month);
 if mon<>date_trunc('month',mon)::date or mon>current_month or mon<date '2000-01-01' then raise exception 'Choose a valid month';end if;
 pending:=mon<current_month and mon>=coalesce(cfg.first_month,current_month) and not exists(select from schools_private.monthly_salary_cycles cy where cy.school_id=s and cy.month_start=mon);
 if action='months' then
  return coalesce((select jsonb_agg(m order by m desc) from (select distinct month_start m from schools_private.monthly_salary_bills b where b.school_id=s and (manager or b.employee_id=me)) x),'[]');
 end if;
 if action='list' then
  off:=greatest(0,coalesce((input->>'offset')::int,0));
  if mon=current_month or pending then
   return coalesce((select jsonb_agg(v) from (select schools_private.monthly_attendance_preview(schools_private.monthly_salary_snapshot(s,p.employee_id,mon,least(localday,(mon+interval '1 month - 1 day')::date)))-'daily' || jsonb_build_object('status',case when pending then 'pending_generation' else 'accruing' end) v
    from schools_private.monthly_payroll_people(s,mon) p where manager or p.employee_id=me order by p.employee_id limit lim offset off) x),'[]');
  end if;
  return coalesce((select jsonb_agg(v) from (select b.snapshot-'daily' || jsonb_build_object('status',case when credited_at is null then 'generated' else 'credited' end,'generated_at',generated_at,'credited_at',credited_at,
    'manual_minor',(select coalesce(sum((x->>'amount_minor')::numeric),0) from jsonb_array_elements(b.adjustments) x)) v
    from schools_private.monthly_salary_bills b where b.school_id=s and b.month_start=mon and (manager or b.employee_id=me) order by b.snapshot->>'employee_name',b.employee_id limit lim offset off) x),'[]');
 end if;
 person:=coalesce((input->>'employee_id')::uuid,me);
 if not manager and person<>me then raise exception 'Payroll access denied' using errcode='42501';end if;
 if action='detail' and (mon=current_month or pending) then
  if not exists(select from schools_private.monthly_payroll_people(s,mon) p where p.employee_id=person) then raise exception 'Employee unavailable';end if;
  return schools_private.monthly_attendance_preview(schools_private.monthly_salary_snapshot(s,person,mon,least(localday,(mon+interval '1 month - 1 day')::date)))||jsonb_build_object('status',case when pending then 'pending_generation' else 'accruing' end,'adjustments','[]'::jsonb);
 end if;
 select * into bill from schools_private.monthly_salary_bills b where b.school_id=s and b.employee_id=person and b.month_start=mon for update;
 if not found then raise exception 'Bill not found';end if;
 if action<>'detail' then
  if not approver or bill.credited_at is not null then raise exception 'Bill is locked or access denied' using errcode='42501';end if;
  if action='refresh' then
   snap:=schools_private.monthly_salary_snapshot(s,person,mon,(mon+interval '1 month - 1 day')::date);
   select coalesce(sum((x->>'amount_minor')::numeric),0) into extra from jsonb_array_elements(bill.adjustments) x;
   if extra>coalesce((snap->>'net_minor')::numeric,0) then raise exception 'Existing deductions exceed refreshed earnings';end if;
   update schools_private.monthly_salary_bills b set snapshot=snap where b.school_id=s and b.employee_id=person and b.month_start=mon returning * into bill;
  elsif action='deduct' then
   amount:=(input->>'amount_minor')::bigint; reason:=btrim(input->>'reason');
   select coalesce(sum((x->>'amount_minor')::numeric),0) into extra from jsonb_array_elements(bill.adjustments) x;
   if amount is null or amount<=0 or extra+amount>coalesce((bill.snapshot->>'net_minor')::numeric,0) or reason is null or length(reason) not between 1 and 500 then raise exception 'Enter a valid deduction and explanation';end if;
   update schools_private.monthly_salary_bills b set adjustments=b.adjustments||jsonb_build_array(jsonb_build_object('amount_minor',amount,'reason',reason,'recorded_at',now(),'actor_id',me))
   where b.school_id=s and b.employee_id=person and b.month_start=mon returning * into bill;
  elsif action='credit' then
   reason:=nullif(btrim(input->>'reason'),'');
   if length(coalesce(reason,''))>500 or bill.snapshot?'issue' or (coalesce((bill.snapshot->>'unresolved_days')::int,0)>0 and (reason is null or length(reason)>500)) then raise exception 'Resolve salary setup or explain attendance review before crediting';end if;
   update schools_private.monthly_salary_bills b set credited_at=now(),credited_by=me,credit_note=reason
   where b.school_id=s and b.employee_id=person and b.month_start=mon returning * into bill;
  else raise exception 'Invalid monthly payroll action';end if;
  perform schools_private.log_write(s,'payroll.monthly_'||action,person);
 end if;
 return bill.snapshot || jsonb_build_object('status',case when bill.credited_at is null then 'generated' else 'credited' end,'generated_at',bill.generated_at,'credited_at',bill.credited_at,'credit_note',bill.credit_note,
 'adjustments',bill.adjustments,'manual_minor',(select coalesce(sum((x->>'amount_minor')::numeric),0) from jsonb_array_elements(bill.adjustments) x));
end $$;
commit;
