
create table schools_private.monthly_payroll_settings (
 school_id uuid primary key references public.schools(id) on delete cascade,
 generation_day integer not null default 1 check(generation_day between 1 and 28),
 first_month date not null default date_trunc('month',current_date)::date,
 updated_at timestamptz not null default now()
);
create table schools_private.monthly_salary_bills (
 school_id uuid not null references public.schools(id),
 employee_id uuid not null, month_start date not null,
 snapshot jsonb not null, adjustments jsonb not null default '[]',
 generated_at timestamptz not null default now(), credited_at timestamptz, credited_by uuid,
 credit_note text,
 primary key(school_id,employee_id,month_start)
);
create table schools_private.monthly_salary_cycles (
 school_id uuid not null references public.schools(id), month_start date not null, generated_at timestamptz not null default now(),
 primary key(school_id,month_start)
);
alter table schools_private.monthly_salary_cycles enable row level security;
revoke all on schools_private.monthly_salary_cycles from public,anon,authenticated;
alter table schools_private.monthly_payroll_settings enable row level security;
alter table schools_private.monthly_salary_bills enable row level security;
revoke all on schools_private.monthly_payroll_settings,schools_private.monthly_salary_bills from public,anon,authenticated;
insert into schools_private.monthly_payroll_settings(school_id) select id from public.schools where status='active' on conflict do nothing;

create function schools_private.monthly_salary_snapshot(s uuid, person uuid, mon date, through_day date) returns jsonb
language plpgsql stable set search_path='' as $$
declare nm text; b text; c text; rate numeric; dd numeric; dh numeric; templ boolean:=false; tname text;
 zone text; last_day date:=(mon+interval '1 month - 1 day')::date; d date; a record; clock_m numeric;
 has_open boolean; stat text; sched numeric; worked numeric; gross numeric; deduction numeric;
 total_g numeric:=0; total_d numeric:=0; total_m numeric:=0; total_days integer:=0; unresolved integer:=0;
 daily jsonb:='[]'; issue text; digits integer; day_count integer:=last_day-mon+1;
begin
 select display_name into nm from public.school_staff_directory where school_id=s and user_id=person;
 select timezone into zone from public.school_settings where school_id=s;
 if zone is null or not exists(select from pg_catalog.pg_timezone_names where name=zone) then zone:='UTC'; end if;
 select t.basis,t.currency,coalesce(x.override_rate_minor,t.rate_minor),t.name,
 schools_private.scaled_pay_deduction(t.deduction_day_minor,coalesce(x.override_rate_minor,t.rate_minor),t.rate_minor),
 schools_private.scaled_pay_deduction(t.deduction_hour_minor,coalesce(x.override_rate_minor,t.rate_minor),t.rate_minor)
 into b,c,rate,tname,dd,dh from schools_private.teacher_pay_template_assignments x
 join schools_private.pay_rule_templates t on t.school_id=x.school_id and t.id=x.template_id
 where x.school_id=s and x.teacher_id=person;
 templ:=found;
 if not templ then
  select r.basis,r.currency,r.rate_minor into b,c,rate from schools_private.teacher_pay_rules r where r.school_id=s and r.teacher_id=person;
  if not found then select r.basis,r.currency,r.rate_minor into b,c,rate from schools_private.employee_salary_rules r where r.school_id=s and r.employee_id=person;end if;
 end if;
 if rate is null or b not in ('monthly','per_day','per_hour') then
  return jsonb_build_object('employee_id',person,'employee_name',coalesce(nm,'Employee'),'month',mon,'basis',b,'currency',c,'rate_minor',rate,
   'issue',case when rate is null then 'Salary not configured' else 'Per-period pay requires manual review' end,'daily','[]'::jsonb);
 end if;
 select f.digits into digits from schools_private.fee_currencies f where f.code=c;
 for d in select mon+i from generate_series(0,least(through_day,last_day)-mon) i loop
  select x.status,x.scheduled_work_minutes,x.worked_minutes into a from schools_private.employee_attendance x where x.school_id=s and x.employee_id=person and x.work_date=d;
  select coalesce(sum(extract(epoch from (least(e.clocked_out_at,((d+1)::timestamp at time zone zone))-greatest(e.clocked_in_at,(d::timestamp at time zone zone))))/60) filter(where e.clocked_out_at is not null),0),
   coalesce(bool_or(e.clocked_out_at is null),false)
  into clock_m,has_open from public.school_staff_time_entries e where e.school_id=s and e.employee_id=person
    and e.clocked_in_at<((d+1)::timestamp at time zone zone)
    and (e.clocked_out_at>(d::timestamp at time zone zone) or (e.clocked_out_at is null and e.clocked_in_at >= (d::timestamp at time zone zone)));
  clock_m:=greatest(0,round(clock_m));
  stat:=coalesce(a.status,case when has_open then 'clock_in_open' when clock_m>0 then 'clocked' else 'unrecorded' end);
  sched:=coalesce(a.scheduled_work_minutes,clock_m);
  worked:=case when stat='paid_leave' then sched when stat in ('absent','unpaid_leave','holiday') then 0 else coalesce(a.worked_minutes,clock_m) end;
  if stat in ('unrecorded','clock_in_open') or (stat='present' and a.worked_minutes is null and clock_m=0) or has_open then unresolved:=unresolved+1;end if;
  gross:=0; deduction:=0;
  if b='monthly' then
   gross:=round(rate*(d-mon+1)/day_count)-round(rate*(d-mon)/day_count);
   if stat in ('absent','unpaid_leave') then deduction:=case when templ then dd else rate/day_count end;
   elsif stat='present' and templ then deduction:=dh*greatest(0,sched-worked)/60;end if;
  elsif b='per_day' then
   if stat in ('present','paid_leave','clocked') and (worked>0 or stat='paid_leave') then gross:=rate;
   elsif stat in ('absent','unpaid_leave') then gross:=rate;deduction:=case when templ then dd else rate end;end if;
   if stat='present' and templ then deduction:=dh*greatest(0,sched-worked)/60;end if;
  else
   if stat in ('present','paid_leave','clocked') then
    gross:=rate*greatest(sched,worked)/60;
    deduction:=case when templ then dh else rate end*greatest(0,sched-worked)/60;
   elsif stat in ('absent','unpaid_leave') then gross:=rate*sched/60;deduction:=case when templ then dd else gross end;end if;
  end if;
  gross:=round(gross);deduction:=least(case when b='monthly' then greatest(0,rate-total_d) else gross end,greatest(0,round(deduction)));
  total_g:=total_g+gross;total_d:=total_d+deduction;total_m:=total_m+worked; if worked>0 then total_days:=total_days+1;end if;
  daily:=daily||jsonb_build_array(jsonb_build_object('date',d,'status',stat,'scheduled_minutes',sched,'worked_minutes',worked,'clock_minutes',clock_m,'open_clock',has_open,'gross_minor',gross,'deduction_minor',deduction,'net_minor',gross-deduction));
 end loop;
 return jsonb_build_object('employee_id',person,'employee_name',coalesce(nm,'Employee'),'month',mon,'basis',b,'currency',c,'minor_digits',digits,'rate_minor',rate,
 'template',tname,'deduction_day_minor',dd,'deduction_hour_minor',dh,'gross_minor',total_g,'deduction_minor',total_d,'net_minor',total_g-total_d,
 'worked_days',total_days,'worked_minutes',total_m,'unresolved_days',unresolved,'daily',daily);
end $$;
revoke all on function schools_private.monthly_salary_snapshot(uuid,uuid,date,date) from public,anon,authenticated;

create function schools_private.monthly_payroll_people(s uuid, mon date) returns table(employee_id uuid)
language sql stable set search_path='' as $$
 select d.user_id from public.school_staff_directory d where d.school_id=s and (
 exists(select from public.school_memberships m where m.school_id=s and m.user_id=d.user_id and m.role=d.staff_role and m.active)
 or exists(select from schools_private.employee_attendance a where a.school_id=s and a.employee_id=d.user_id and a.work_date>=mon and a.work_date<mon+interval '1 month')
 or exists(select from public.school_staff_time_entries e where e.school_id=s and e.employee_id=d.user_id and e.clocked_in_at>=mon::timestamp and e.clocked_in_at<mon+interval '1 month')
 )
 and not exists(select from public.school_payroll_runs r join public.school_payroll_lines l on l.school_id=r.school_id and l.run_id=r.id
 where r.school_id=s and l.employee_id=d.user_id and r.starts_on<mon+interval '1 month' and r.ends_on>=mon)
$$;
revoke all on function schools_private.monthly_payroll_people(uuid,date) from public,anon,authenticated;

create function schools_private.run_monthly_salary_bills() returns integer
language plpgsql set search_path='' as $$
declare sc record; mon date; localday date; cfg record; p record; inserted integer:=0; n integer;
begin
 for sc in select s.id,case when exists(select from pg_catalog.pg_timezone_names z where z.name=t.timezone) then t.timezone else 'UTC' end zone
 from public.schools s left join public.school_settings t on t.school_id=s.id where s.status='active' loop
  localday:=(now() at time zone sc.zone)::date;
  insert into schools_private.monthly_payroll_settings(school_id,first_month) values(sc.id,date_trunc('month',localday)::date) on conflict do nothing;
  select * into cfg from schools_private.monthly_payroll_settings where school_id=sc.id;
  for mon in select x::date from generate_series(cfg.first_month::timestamp,(date_trunc('month',localday)-interval '1 month')::timestamp,interval '1 month') x loop
   if localday < (mon+interval '1 month')::date+cfg.generation_day-1 then continue;end if;
   insert into schools_private.monthly_salary_cycles(school_id,month_start) values(sc.id,mon) on conflict do nothing;
   if not found then continue; end if;
   insert into schools_private.monthly_salary_bills(school_id,employee_id,month_start,snapshot)
   select sc.id,ppl.employee_id,mon,schools_private.monthly_salary_snapshot(sc.id,ppl.employee_id,mon,(mon+interval '1 month - 1 day')::date)
   from schools_private.monthly_payroll_people(sc.id,mon) ppl
   where not exists(select from schools_private.monthly_salary_bills b where b.school_id=sc.id and b.employee_id=ppl.employee_id and b.month_start=mon)
   on conflict do nothing;
   get diagnostics n=row_count;inserted:=inserted+n;
  end loop;
 end loop;
 return inserted;
end $$;
revoke all on function schools_private.run_monthly_salary_bills() from public,anon,authenticated;

create function schools_private.monthly_salary_action(s uuid, action text, input jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare me uuid:=auth.uid(); manager boolean; approver boolean; localday date; zone text; mon date; current_month date;
 person uuid; bill schools_private.monthly_salary_bills%rowtype; cfg schools_private.monthly_payroll_settings%rowtype; result jsonb;
 amount bigint; reason text; extra numeric; snap jsonb; off integer; lim integer:=50;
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
 if action='months' then
  return coalesce((select jsonb_agg(m order by m desc) from (select distinct month_start m from schools_private.monthly_salary_bills b where b.school_id=s and (manager or b.employee_id=me)) x),'[]');
 end if;
 if action='list' then
  off:=greatest(0,coalesce((input->>'offset')::int,0));
  if mon=current_month then
   return coalesce((select jsonb_agg(v) from (select schools_private.monthly_salary_snapshot(s,p.employee_id,mon,localday)-'daily' || jsonb_build_object('status','accruing') v
    from schools_private.monthly_payroll_people(s,mon) p where manager or p.employee_id=me order by p.employee_id limit lim offset off) x),'[]');
  end if;
  return coalesce((select jsonb_agg(v) from (select b.snapshot-'daily' || jsonb_build_object('status',case when credited_at is null then 'generated' else 'credited' end,'generated_at',generated_at,'credited_at',credited_at,
    'manual_minor',(select coalesce(sum((x->>'amount_minor')::numeric),0) from jsonb_array_elements(b.adjustments) x)) v
    from schools_private.monthly_salary_bills b where b.school_id=s and b.month_start=mon and (manager or b.employee_id=me) order by b.snapshot->>'employee_name',b.employee_id limit lim offset off) x),'[]');
 end if;
 person:=coalesce((input->>'employee_id')::uuid,me);
 if not manager and person<>me then raise exception 'Payroll access denied' using errcode='42501';end if;
 if action='detail' and mon=current_month then
  if not exists(select from schools_private.monthly_payroll_people(s,mon) p where p.employee_id=person) then raise exception 'Employee unavailable';end if;
  return schools_private.monthly_salary_snapshot(s,person,mon,localday)||jsonb_build_object('status','accruing','adjustments','[]'::jsonb);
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
revoke all on function schools_private.monthly_salary_action(uuid,text,jsonb) from public,anon;
grant execute on function schools_private.monthly_salary_action(uuid,text,jsonb) to authenticated;
create function public.schools_monthly_salary(p_school_id uuid,p_action text,p_input jsonb default '{}') returns jsonb
language sql set search_path='' as $$ select schools_private.monthly_salary_action(p_school_id,p_action,p_input) $$;
revoke all on function public.schools_monthly_salary(uuid,text,jsonb) from public,anon;
grant execute on function public.schools_monthly_salary(uuid,text,jsonb) to authenticated;
do $cron$ begin
 if to_regprocedure('cron.schedule(text,text,text)') is not null then
  perform cron.schedule('schools-monthly-salary-bills','15 * * * *','select schools_private.run_monthly_salary_bills()');
 else raise warning 'Install pg_cron and schedule schools_private.run_monthly_salary_bills() on managed deployments';end if;
end $cron$;
