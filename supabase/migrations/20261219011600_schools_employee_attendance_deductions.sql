begin;
-- Only a private, audited adjustment is recorded. Do not write salary bills here.
create table schools_private.employee_attendance_deductions (
 school_id uuid not null, employee_id uuid not null, work_date date not null,
 currency text not null references schools_private.fee_currencies(code),
 amount_minor bigint not null check(amount_minor between 1 and 1000000000000),
 reason text not null check(char_length(btrim(reason)) between 1 and 500),
 updated_by uuid references auth.users(id) on delete set null,
 revision timestamptz not null default clock_timestamp(),
 primary key(school_id,employee_id,work_date),
 foreign key(school_id,employee_id,work_date) references schools_private.employee_attendance(school_id,employee_id,work_date) on delete restrict
);
create index employee_attendance_deductions_day_idx on schools_private.employee_attendance_deductions(school_id,work_date,employee_id);
alter table schools_private.employee_attendance_deductions enable row level security;
revoke all on schools_private.employee_attendance_deductions from public,anon,authenticated,service_role;

create table schools_private.employee_attendance_deduction_audit (
 id bigint generated always as identity primary key,
 school_id uuid not null, employee_id uuid not null, work_date date not null,
 action text not null check(action in ('save','clear')),
 currency text not null, amount_minor bigint not null, reason text not null,
 actor_id uuid references auth.users(id) on delete set null,
 recorded_at timestamptz not null default clock_timestamp()
);
alter table schools_private.employee_attendance_deduction_audit enable row level security;
revoke all on schools_private.employee_attendance_deduction_audit from public,anon,authenticated,service_role;

create function schools_private.attendance_deduction_month_lock(s uuid,mon date) returns void
language sql volatile set search_path='' as $$
 select pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended('schools_attendance_deduction_month:'||s::text||':'||(mon-date '2000-01-01')::text,0))
$$;
revoke all on function schools_private.attendance_deduction_month_lock(uuid,date) from public,anon,authenticated,service_role;

create function schools_private.monthly_salary_snapshot_base(s uuid, person uuid, mon date, through_day date) returns jsonb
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
revoke all on function schools_private.monthly_salary_snapshot_base(uuid,uuid,date,date) from public,anon,authenticated,service_role;

-- Keep the existing snapshot signature for current previews, past manual refreshes
-- and future generation. Read each saved deduction at most once.
create or replace function schools_private.monthly_salary_snapshot(s uuid,person uuid,mon date,through_day date) returns jsonb
language plpgsql stable set search_path='' as $$
declare raw jsonb; verified jsonb; days jsonb:='[]'; entry jsonb; line record;
 budget numeric; used numeric:=0; applied numeric; d date;
begin
 raw:=schools_private.monthly_salary_snapshot_base(s,person,mon,through_day);
 if raw?'issue' or not exists(select from schools_private.employee_attendance_deductions e
   where e.school_id=s and e.employee_id=person and e.work_date between mon and least(through_day,(mon+interval '1 month - 1 day')::date)) then
  return raw;
 end if;
 verified:=schools_private.monthly_attendance_preview(raw);
 -- Never make verified monthly earnings negative, even if a revised pay rule
 -- or a clock correction reduced the amount since the deduction was recorded.
 budget:=greatest(0,least((raw->>'net_minor')::numeric,(verified->>'net_minor')::numeric));
 for entry in select value from jsonb_array_elements(raw->'daily') loop
  d:=(entry->>'date')::date;
  select e.currency,e.amount_minor,e.reason into line from schools_private.employee_attendance_deductions e
  where e.school_id=s and e.employee_id=person and e.work_date=d;
  if found then
   applied:=case when entry->>'status'='present' and line.currency=raw->>'currency'
    then least(line.amount_minor,greatest((entry->>'net_minor')::numeric,0),greatest(budget-used,0)) else 0 end;
   used:=used+applied;
   entry:=entry||jsonb_build_object('automatic_deduction_minor',(entry->>'deduction_minor')::numeric,
    'attendance_deduction_requested_minor',line.amount_minor,'attendance_deduction_minor',applied,
    'attendance_deduction_reason',line.reason,'attendance_deduction_currency',line.currency,
    'deduction_minor',(entry->>'deduction_minor')::numeric+applied,'net_minor',(entry->>'net_minor')::numeric-applied);
  end if;
  days:=days||jsonb_build_array(entry);
 end loop;
 return raw||jsonb_build_object('attendance_deduction_minor',used,'automatic_deduction_minor',(raw->>'deduction_minor')::numeric,
  'deduction_minor',(raw->>'deduction_minor')::numeric+used,'net_minor',(raw->>'net_minor')::numeric-used,'daily',days);
end $$;

create or replace function schools_private.run_monthly_salary_bills() returns integer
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
   perform schools_private.attendance_deduction_month_lock(sc.id,mon);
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

create function public.schools_employee_attendance_deduction(p_school_id uuid,p_action text,p_input jsonb)
returns jsonb language plpgsql security definer set search_path='' as $$
declare
 actor uuid:=auth.uid(); person uuid; d date; mon date; local_today date; zone text; closed boolean; first_mon date;
 writer boolean; raw jsonb; verified jsonb; with_other jsonb; date_row jsonb; minute_status text;
 cap numeric; budget numeric; already_applied numeric; candidate numeric; cur text; digits integer; why text;
 rev timestamptz; observed_attendance timestamptz; current_attendance jsonb; rec schools_private.employee_attendance_deductions%rowtype;
begin
 if actor is null or not coalesce(schools_private.payroll_manager(p_school_id),false) then
  raise exception 'Employee attendance deduction access required' using errcode='42501';end if;
 if p_action is null or p_action not in ('list','read','save','save_present','clear') or jsonb_typeof(p_input) is distinct from 'object' then
  raise exception 'Invalid attendance deduction action' using errcode='22023';end if;
 writer:=coalesce(schools_private.has_role(p_school_id,array['owner','administrator']::public.school_role[]),false);
 d:=schools_private.employee_register_date(p_input->>'work_date');
 if d is null then raise exception 'Choose a valid attendance date' using errcode='22023';end if;
 if p_action='list' then
  return coalesce((select jsonb_agg(jsonb_build_object('employee_id',e.employee_id,'work_date',e.work_date,'currency',e.currency,
    'amount_minor',e.amount_minor,'reason',e.reason,'revision',e.revision) order by e.employee_id)
   from schools_private.employee_attendance_deductions e where e.school_id=p_school_id and e.work_date=d),'[]'::jsonb);
 end if;
 person:=(p_input->>'employee_id')::uuid;
 if not exists(select from public.school_staff_directory t where t.school_id=p_school_id and t.user_id=person) then
  raise exception 'Employee not found' using errcode='22023';end if;
 zone:=schools_private.planning_zone(p_school_id);
 local_today:=(statement_timestamp() at time zone zone)::date;
 mon:=date_trunc('month',d)::date;
 if p_action<>'read' then
  if not writer then raise exception 'Only a School Owner or Administrator can change payroll deductions' using errcode='42501';end if;
  perform 1 from public.school_memberships m where m.school_id=p_school_id and m.user_id=actor
   and m.role in ('owner','administrator') and m.active for share;
  if not found then raise exception 'Attendance deduction access required' using errcode='42501';end if;
  perform schools_private.attendance_deduction_month_lock(p_school_id,mon);
 end if;
 select first_month into first_mon from schools_private.monthly_payroll_settings where school_id=p_school_id;
 closed:=mon<coalesce(first_mon,date_trunc('month',local_today)::date)
  or exists(select from schools_private.monthly_salary_cycles b where b.school_id=p_school_id and b.month_start=mon)
  or exists(select from schools_private.monthly_salary_bills b where b.school_id=p_school_id and b.employee_id=person and b.month_start=mon)
  or exists(select from public.school_payroll_runs r join public.school_payroll_lines l on l.school_id=r.school_id and l.run_id=r.id
     where r.school_id=p_school_id and l.employee_id=person and r.starts_on<mon+interval '1 month' and r.ends_on>=mon);
 select e.* into rec from schools_private.employee_attendance_deductions e
 where e.school_id=p_school_id and e.employee_id=person and e.work_date=d;
 if p_action<>'read' then
  if closed or d>local_today then raise exception 'This attendance date is outside an open payroll period' using errcode='40001';end if;
  if not(p_input?'revision') then raise exception 'Reload the attendance deduction before saving' using errcode='40001';end if;
  rev:=schools_private.employee_register_revision(p_input->>'revision');
  if rec.revision is distinct from rev then raise exception 'Attendance deduction changed; reload before saving' using errcode='40001';end if;
  if p_action='clear' then
   if rec.revision is null then raise exception 'There is no attendance deduction to remove' using errcode='22023';end if;
   delete from schools_private.employee_attendance_deductions e where e.school_id=p_school_id and e.employee_id=person and e.work_date=d;
   insert into schools_private.employee_attendance_deduction_audit(school_id,employee_id,work_date,action,currency,amount_minor,reason,actor_id)
   values(p_school_id,person,d,'clear',rec.currency,rec.amount_minor,rec.reason,actor);
   perform schools_private.log_write(p_school_id,'employee_attendance_deduction.cleared',person);
   return public.schools_employee_attendance_deduction(p_school_id,'read',jsonb_build_object('employee_id',person,'work_date',d));
  end if;
  if not exists(select from public.school_staff_directory t join public.school_memberships m
      on m.school_id=t.school_id and m.user_id=t.user_id and m.role=t.staff_role and m.active
      where t.school_id=p_school_id and t.user_id=person) then
   raise exception 'Choose an active employee' using errcode='22023';end if;
  why:=btrim(p_input->>'reason');
  if jsonb_typeof(p_input->'amount_minor') is distinct from 'number'
    or coalesce(p_input->>'amount_minor','') !~ '^[0-9]{1,13}$' or why is null or char_length(why) not between 1 and 500 then
   raise exception 'Enter a whole minor-unit amount and a reason' using errcode='22023';end if;
  candidate:=(p_input->>'amount_minor')::numeric;
  if candidate not between 1 and 1000000000000 then raise exception 'Enter a valid positive deduction' using errcode='22023';end if;
  if p_action='save_present' then
   if not(p_input?'attendance_revision') then raise exception 'Reload the attendance entry before saving' using errcode='40001';end if;
   current_attendance:=schools_private.employee_attendance_action(p_school_id,'save',jsonb_build_object('employee_id',person,
      'work_date',d,'status','present','updated_at',p_input->'attendance_revision'));
  end if;
  select a.status,a.updated_at into minute_status,observed_attendance from schools_private.employee_attendance a
   where a.school_id=p_school_id and a.employee_id=person and a.work_date=d for share;
  if minute_status is distinct from 'present' then raise exception 'Save the employee as Present before applying a deduction' using errcode='22023';end if;
 else
  select a.status,a.updated_at into minute_status,observed_attendance from schools_private.employee_attendance a
   where a.school_id=p_school_id and a.employee_id=person and a.work_date=d;
 end if;
 raw:=schools_private.monthly_salary_snapshot_base(p_school_id,person,mon,least(local_today,(mon+interval '1 month - 1 day')::date));
 cur:=raw->>'currency';digits:=(raw->>'minor_digits')::integer;
 if not(raw?'issue') and cur is not null and digits is not null and minute_status='present' and not closed and d<=local_today then
  verified:=schools_private.monthly_attendance_preview(raw);
  with_other:=schools_private.monthly_salary_snapshot(p_school_id,person,mon,least(local_today,(mon+interval '1 month - 1 day')::date));
  select j into date_row from jsonb_array_elements(raw->'daily') j where j->>'date'=d::text;
  select coalesce(sum((j->>'attendance_deduction_minor')::numeric),0) into already_applied
   from jsonb_array_elements(with_other->'daily') j where j->>'date'<>d::text;
  budget:=greatest(0,least((raw->>'net_minor')::numeric,(verified->>'net_minor')::numeric)-already_applied);
  cap:=greatest(0,least((date_row->>'net_minor')::numeric,budget));
 end if;
 if p_action in ('save','save_present') then
  if raw?'issue' or cur is null or digits is null or (p_input->>'currency') is distinct from cur then
   raise exception 'Deduction currency must match the configured employee salary' using errcode='22023';end if;
  if candidate>coalesce(cap,0) then raise exception 'Deduction exceeds available earnings for this date' using errcode='22023';end if;
  insert into schools_private.employee_attendance_deductions(school_id,employee_id,work_date,currency,amount_minor,reason,updated_by)
  values(p_school_id,person,d,cur,candidate,why,actor)
  on conflict(school_id,employee_id,work_date) do update set currency=excluded.currency,amount_minor=excluded.amount_minor,
   reason=excluded.reason,updated_by=excluded.updated_by,
   revision=greatest(clock_timestamp(),employee_attendance_deductions.revision+interval '1 microsecond')
  returning * into rec;
  insert into schools_private.employee_attendance_deduction_audit(school_id,employee_id,work_date,action,currency,amount_minor,reason,actor_id)
  values(p_school_id,person,d,'save',rec.currency,rec.amount_minor,rec.reason,actor);
  perform schools_private.log_write(p_school_id,'employee_attendance_deduction.saved',person);
 end if;
 return jsonb_build_object('employee_id',person,'work_date',d,'status',coalesce(minute_status,'unmarked'),'currency',cur,'minor_digits',digits,
  'max_minor',cap,'amount_minor',rec.amount_minor,'deduction_currency',rec.currency,'reason',rec.reason,'revision',rec.revision,
  'attendance_updated_at',observed_attendance,'can_edit',writer and not closed and d<=local_today and cur is not null and digits is not null and not(raw?'issue'),
  'can_clear',writer and not closed and d<=local_today and rec.revision is not null,
  'issue',case when closed then 'Payroll for this period is closed' when d>local_today then 'Future attendance cannot be adjusted'
   else raw->>'issue' end);
end $$;
revoke all on function public.schools_employee_attendance_deduction(uuid,text,jsonb) from public,anon,authenticated,service_role;
grant execute on function public.schools_employee_attendance_deduction(uuid,text,jsonb) to authenticated;
notify pgrst,'reload schema';
commit;
