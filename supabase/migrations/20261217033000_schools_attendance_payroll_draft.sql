begin;
-- A provenance snapshot for reviewed payroll drafts; it never seeds or modifies any run.
create table schools_private.attendance_payroll_generations (
 school_id uuid not null,
 run_id uuid not null,
 month_start date not null,
 currency text not null references schools_private.fee_currencies(code),
 employee_ids uuid[] not null check (cardinality(employee_ids) between 1 and 100),
 preview_revision text not null check (preview_revision ~ '^[0-9a-f]{64}$'),
 reviewed_by uuid references auth.users(id) on delete set null,
 reviewed_at timestamptz not null default clock_timestamp(),
 evidence jsonb not null check (jsonb_typeof(evidence)='array'),
 primary key (school_id,run_id),
 unique (school_id,month_start),
 foreign key (school_id,run_id) references public.school_payroll_runs(school_id,id) on delete restrict
);
alter table schools_private.attendance_payroll_generations enable row level security;
revoke all on schools_private.attendance_payroll_generations from public,anon,authenticated,service_role;

create function schools_private.attendance_payroll_preview_line(school uuid, person uuid, from_day date, until_day date, pay_currency text)
returns jsonb language plpgsql stable set search_path='' as $$
declare staff_name text; salary jsonb; salary_rate numeric; basis text;
  issues text[]:='{}'; roster jsonb; missing jsonb; bad_minutes jsonb; gross numeric; deductions numeric;
  marked integer; working_days integer; unpaid_days integer; total_minutes bigint; unpaid_minutes bigint;
begin
 select d.display_name into staff_name from public.school_staff_directory d
 join public.school_memberships m on m.school_id=d.school_id and m.user_id=d.user_id and m.role=d.staff_role and m.active
 where d.school_id=school and d.user_id=person;
 if not found then
  return jsonb_build_object('line',jsonb_build_object('employee_id',person,'display_name','','basis',null,'rate_minor',null,
   'gross_minor',null,'deductions_minor',null,'net_minor',null,'marked_days',null,'unpaid_days',null,'scheduled_minutes',null,
   'unpaid_minutes',null,'missing_dates','[]'::jsonb,'issues',jsonb_build_array('ineligible_employee')),'evidence','{}'::jsonb);
 end if;
 salary:=schools_private.employee_salary_action(school,person,'read','{}'::jsonb);
 basis:=salary->>'basis';salary_rate:=(salary->>'rate_minor')::numeric;
 if not coalesce((salary->>'configured')::boolean,false) then issues:=array_append(issues,'missing_salary');
 elsif basis not in ('monthly','per_day','per_hour') then issues:=array_append(issues,'legacy_per_period');
 elsif salary->>'currency' is distinct from pay_currency then issues:=array_append(issues,'currency_mismatch');
 end if;
 with expected as (select from_day+d as work_date from generate_series(0,until_day-from_day) d)
 select count(a.work_date), count(*) filter(where a.scheduled_work_minutes>0),
  count(*) filter(where a.status in ('absent','unpaid_leave')),
  coalesce(sum(a.scheduled_work_minutes),0),
  coalesce(sum(a.scheduled_work_minutes) filter(where a.status in ('absent','unpaid_leave')),0),
  coalesce(jsonb_agg(e.work_date order by e.work_date) filter(where a.work_date is null),'[]'::jsonb),
  coalesce(jsonb_agg(e.work_date order by e.work_date) filter(where
    (a.status='present' and (a.scheduled_work_minutes=0 or a.worked_minutes is distinct from a.scheduled_work_minutes))
    or (a.status='paid_leave' and a.scheduled_work_minutes=0)),'[]'::jsonb),
  coalesce(jsonb_agg(jsonb_build_object('date',a.work_date,'status',a.status,'scheduled',a.scheduled_work_minutes,
    'worked',a.worked_minutes,'updated_at',a.updated_at) order by e.work_date) filter(where a.work_date is not null),'[]'::jsonb)
 into marked,working_days,unpaid_days,total_minutes,unpaid_minutes,missing,bad_minutes,roster
 from expected e left join schools_private.employee_attendance a on a.school_id=school and a.employee_id=person and a.work_date=e.work_date;
 if jsonb_array_length(missing)>0 then issues:=array_append(issues,'missing_attendance');end if;
 if jsonb_array_length(bad_minutes)>0 then issues:=array_append(issues,'reconcile_work_minutes');end if;
 if cardinality(issues)=0 then
  if basis='monthly' then
   gross:=salary_rate;deductions:=round(salary_rate*unpaid_days/(until_day-from_day+1));
  elsif basis='per_day' then
   gross:=salary_rate*working_days;deductions:=salary_rate*unpaid_days;
  else
   gross:=round(salary_rate*total_minutes/60);deductions:=round(salary_rate*unpaid_minutes/60);
  end if;
  if gross<0 or gross>1000000000000 or deductions>gross then
   issues:=array_append(issues,'amount_exceeds_limit');gross:=null;deductions:=null;
  end if;
 end if;
 return jsonb_build_object('line',jsonb_build_object('employee_id',person,'display_name',staff_name,
   'basis',basis,'rate_minor',salary_rate,'gross_minor',gross,'deductions_minor',deductions,'net_minor',gross-deductions,
   'marked_days',marked,'unpaid_days',unpaid_days,'scheduled_minutes',total_minutes,'unpaid_minutes',unpaid_minutes,
   'missing_dates',missing,'unresolved_dates',bad_minutes,'issues',to_jsonb(issues)),
  'evidence',jsonb_build_object('employee_id',person,'salary_revision',salary->'updated_at','salary_basis',basis,
   'currency',salary->>'currency','rate_minor',salary_rate,'roster',roster));
end $$;

create function schools_private.generate_attendance_payroll_action(school uuid, action text, input jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare from_day date; until_day date; pay_currency text; school_zone text;
 people uuid[]; item jsonb; person uuid; line jsonb; lines jsonb:='[]'::jsonb; evidence jsonb:='[]'::jsonb;
 revision text; issues text[]:='{}'; ready boolean; period_id uuid; period_status text; md schools_private.attendance_payroll_generations%rowtype;
begin
 if auth.uid() is null or not coalesce(schools_private.payroll_manager(school),false) then
  raise exception 'Payroll access denied' using errcode='42501';
 end if;
 if action is null or action not in ('preview','generate') or jsonb_typeof(input) is distinct from 'object' then
  raise exception 'Invalid attendance payroll action' using errcode='22023';
 end if;
 if not(input ?& array['month','employee_ids','currency']) or
   (input->>'month') is null or (input->>'month') !~ '^[0-9]{4}-(0[1-9]|1[0-2])$' or
   jsonb_typeof(input->'employee_ids') is distinct from 'array' then
  raise exception 'Choose a whole calendar month, currency and employees' using errcode='22023';
 end if;
 if jsonb_array_length(input->'employee_ids') not between 1 and 100 or exists(
  select from jsonb_array_elements(input->'employee_ids') e(value)
  where jsonb_typeof(e.value)<>'string' or (e.value#>>'{}') !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$') then
  raise exception 'Choose between 1 and 100 valid employees' using errcode='22023';
 end if;
 select array_agg(distinct v::uuid order by v::uuid) into people from jsonb_array_elements_text(input->'employee_ids') j(v);
 if cardinality(people)<>jsonb_array_length(input->'employee_ids') then raise exception 'Select each employee once' using errcode='22023';end if;
 from_day:=schools_private.employee_register_date((input->>'month')||'-01');
 until_day:=(from_day+interval '1 month -1 day')::date;
 pay_currency:=upper(btrim(input->>'currency'));
 if not exists(select from schools_private.fee_currencies c where c.code=pay_currency) then
  raise exception 'Choose a supported currency; amounts cannot be converted' using errcode='22023';
 end if;
 if action='generate' then
  if input->'review_full_month' is distinct from 'true'::jsonb or (input->>'preview_revision') is null or
   (input->>'preview_revision') !~ '^[0-9a-f]{64}$' then
   raise exception 'Review the full calendar month and confirm the preview before generating' using errcode='22023';
  end if;
  -- Manual payroll creation obtains this same lock before checking for overlap.
  perform 1 from public.schools s where s.id=school and s.status='active' for update;
  if not found then raise exception 'Active school not found' using errcode='42501';end if;
  select * into md from schools_private.attendance_payroll_generations g where g.school_id=school and g.month_start=from_day;
  if found and md.currency=pay_currency and md.employee_ids=people and md.preview_revision=input->>'preview_revision' then
   select r.status into period_status from public.school_payroll_runs r where r.school_id=school and r.id=md.run_id;
   return jsonb_build_object('run_id',md.run_id,'status',period_status,'reused',true,'month',input->>'month',
    'starts_on',from_day,'ends_on',until_day,'currency',pay_currency);
  end if;
  select s.timezone into school_zone from public.school_settings s where s.school_id=school for share;
 else
  select s.timezone into school_zone from public.school_settings s where s.school_id=school;
 end if;
 if school_zone is null or not exists(select from pg_catalog.pg_timezone_names where name=school_zone) then school_zone:='UTC';end if;
 if until_day >= (statement_timestamp() at time zone school_zone)::date then issues:=array_append(issues,'month_not_closed');end if;
 select r.id into period_id from public.school_payroll_runs r where r.school_id=school and r.starts_on<=until_day and r.ends_on>=from_day
 order by r.starts_on,r.id limit 1;
 if period_id is not null then issues:=array_append(issues,'period_already_exists');end if;
 if action='generate' and cardinality(issues)>0 then raise exception 'The month is not closed or overlaps an existing payroll period' using errcode='22023';end if;
 if action='generate' then
  -- Lock each source in stable order. This excludes later changes while the evidence is verified and used.
  perform 1 from auth.users u join public.school_staff_directory d on d.school_id=school and d.user_id=u.id
   join public.school_memberships m on m.school_id=d.school_id and m.user_id=d.user_id and m.role=d.staff_role and m.active
   where u.id=any(people) order by u.id for update of u;
  perform 1 from public.school_memberships m where m.school_id=school and m.user_id=any(people) order by m.user_id,m.role for share;
  perform 1 from public.school_staff_directory d where d.school_id=school and d.user_id=any(people) order by d.user_id for share;
  perform 1 from schools_private.teacher_pay_rules s where s.school_id=school and s.teacher_id=any(people) order by s.teacher_id for share;
  perform 1 from schools_private.employee_salary_rules s where s.school_id=school and s.employee_id=any(people) order by s.employee_id for share;
  perform 1 from schools_private.employee_attendance a where a.school_id=school and a.employee_id=any(people) and a.work_date between from_day and until_day
    order by a.employee_id,a.work_date for share;
 end if;
 ready:=cardinality(issues)=0;
 foreach person in array people loop
  item:=schools_private.attendance_payroll_preview_line(school,person,from_day,until_day,pay_currency);
  lines:=lines||jsonb_build_array(item->'line');
  evidence:=evidence||jsonb_build_array(item->'evidence');
  if jsonb_array_length(item#>'{line,issues}')<>0 then ready:=false;end if;
 end loop;
 if ready then
  revision:=encode(sha256(convert_to(jsonb_build_object('schema',1,'school',school,'from',from_day,'until',until_day,
   'currency',pay_currency,'lines',lines,'evidence',evidence)::text,'UTF8')),'hex');
 end if;
 if action='preview' then
  return jsonb_build_object('ready',ready,'month',input->>'month','starts_on',from_day,'ends_on',until_day,
   'currency',pay_currency,'preview_revision',revision,'issues',to_jsonb(issues),'lines',lines,'existing_run_id',period_id);
 end if;
 if not ready or revision is distinct from input->>'preview_revision' then
  raise exception 'Payroll evidence or salary changed; refresh and review the new preview' using errcode='40001';
 end if;
 period_id:=public.schools_open_payroll(school,from_day,until_day,pay_currency);
 for line in select value from jsonb_array_elements(lines) loop
  perform public.schools_save_payroll_line(school,period_id,(line->>'employee_id')::uuid,(line->>'gross_minor')::bigint,(line->>'deductions_minor')::bigint);
 end loop;
 insert into schools_private.attendance_payroll_generations(school_id,run_id,month_start,currency,employee_ids,preview_revision,reviewed_by,evidence)
 values(school,period_id,from_day,pay_currency,people,revision,auth.uid(),evidence);
 perform schools_private.log_write(school,'payroll.attendance_draft_generated',period_id);
 return jsonb_build_object('run_id',period_id,'status','draft','reused',false,'month',input->>'month',
  'starts_on',from_day,'ends_on',until_day,'currency',pay_currency,'lines',lines);
end $$;

create function public.schools_generate_attendance_payroll(p_school_id uuid,p_action text default 'preview',p_input jsonb default '{}')
returns jsonb language sql security invoker set search_path='' as $$
 select schools_private.generate_attendance_payroll_action(p_school_id,p_action,p_input)
$$;
revoke all on function schools_private.attendance_payroll_preview_line(uuid,uuid,date,date,text),
 schools_private.generate_attendance_payroll_action(uuid,text,jsonb),public.schools_generate_attendance_payroll(uuid,text,jsonb)
 from public,anon,authenticated,service_role;
grant execute on function schools_private.generate_attendance_payroll_action(uuid,text,jsonb),public.schools_generate_attendance_payroll(uuid,text,jsonb) to authenticated;
notify pgrst,'reload schema';
commit;
