begin;
-- Status and existing evidence are independent. Keep nonnegative minute range
-- checks, but don't delete clock/managed minute history to change a status.
alter table schools_private.employee_attendance
 drop constraint employee_attendance_check,
 drop constraint employee_attendance_check1,
 drop constraint employee_attendance_check2;

create or replace function schools_private.employee_attendance_action(school uuid, action text, input jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare person uuid; from_day date; until_day date; day date; code text; term text; amount integer; skip integer;
 scheduled integer; worked integer; explicit_minutes boolean; revision timestamptz; item schools_private.employee_attendance%rowtype; employee_name text;
begin
 if auth.uid() is null or not coalesce(schools_private.payroll_manager(school),false)
  or (action='save' and not coalesce(schools_private.has_role(school,array['owner','administrator','hr_manager']::public.school_role[]),false)) then
  raise exception 'Employee attendance access required' using errcode='42501';
 end if;
 if action is null or action not in ('roster','list','save') or jsonb_typeof(input) is distinct from 'object' then
  raise exception 'Invalid employee attendance action' using errcode='22023';
 end if;
 amount:=schools_private.employee_register_int(coalesce(input->>'limit','50'),1,100);
 skip:=schools_private.employee_register_int(coalesce(input->>'offset','0'),0,100000);
 if action='roster' then
  term:=lower(btrim(coalesce(input->>'query','')));
  if char_length(term)>120 then raise exception 'Search query too long' using errcode='22023';end if;
  return coalesce((select jsonb_agg(to_jsonb(q) order by lower(q.display_name),q.employee_id) from (
   select d.user_id as employee_id,d.display_name,d.staff_role from public.school_staff_directory d
   join public.school_memberships m on m.school_id=d.school_id and m.user_id=d.user_id and m.role=d.staff_role and m.active
   where d.school_id=school and strpos(lower(d.display_name),term)>0
   order by lower(d.display_name),d.user_id limit amount offset skip
  ) q),'[]'::jsonb);
 end if;
 person:=(input->>'employee_id')::uuid;
 if action='list' then
  from_day:=schools_private.employee_register_date(input->>'starts_on');
  until_day:=schools_private.employee_register_date(input->>'ends_on');
  if from_day is null or until_day is null or until_day-from_day not between 0 and 365 then raise exception 'Choose a valid attendance date range' using errcode='22023';end if;
  if person is not null and not exists(select from public.school_staff_directory d where d.school_id=school and d.user_id=person) then
   raise exception 'Employee not found' using errcode='22023';
  end if;
  return coalesce((select jsonb_agg(to_jsonb(q) order by q.work_date desc,lower(q.display_name),q.employee_id) from (
   select a.employee_id,d.display_name,a.work_date,a.status,a.scheduled_work_minutes,a.worked_minutes,a.updated_at
   from schools_private.employee_attendance a join public.school_staff_directory d on a.school_id=d.school_id and a.employee_id=d.user_id
   where a.school_id=school and a.work_date between from_day and until_day and (person is null or a.employee_id=person)
   order by a.work_date desc,lower(d.display_name),a.employee_id limit amount offset skip
  ) q),'[]'::jsonb);
 end if;
 if not(input ?& array['employee_id','work_date','status','updated_at']) then
  raise exception 'Missing attendance fields' using errcode='22023';
 end if;
 day:=schools_private.employee_register_date(input->>'work_date');
 code:=input->>'status';
 explicit_minutes:=input ?| array['scheduled_work_minutes','worked_minutes'];
 if explicit_minutes then
  -- Preserve backwards compatibility for the existing explicit-minute RPC payload.
  scheduled:=schools_private.employee_register_int(input->>'scheduled_work_minutes',0,1560);
  worked:=schools_private.employee_register_int(input->>'worked_minutes',0,1560);
 elsif input-array['employee_id','work_date','status','updated_at']<>'{}'::jsonb then
  raise exception 'Invalid status-only attendance fields' using errcode='22023';
 else
  -- There is no per-employee schedule source in this register. A zero planned
  -- quantity is neutral; a null actual quantity falls back to staff time in payroll.
  scheduled:=0;worked:=null;
 end if;
 revision:=schools_private.employee_register_revision(input->>'updated_at');
 if person is null or day is null or code is null or code not in ('present','absent','paid_leave','unpaid_leave','holiday') or (explicit_minutes and (scheduled is null
   or (code<>'present' and coalesce(worked,0)<>0) or (code in ('absent','unpaid_leave') and scheduled=0)
   or (code='holiday' and scheduled<>0))) then
  raise exception 'Invalid employee status or minutes' using errcode='22023';
 end if;
 select d.display_name into employee_name from public.school_staff_directory d
 join public.school_memberships m on m.school_id=d.school_id and m.user_id=d.user_id and m.role=d.staff_role and m.active
 where d.school_id=school and d.user_id=person for share of d,m;
 if not found then raise exception 'Active staff directory entry not found' using errcode='22023';end if;
 if revision is null then
  insert into schools_private.employee_attendance(school_id,employee_id,work_date,status,scheduled_work_minutes,worked_minutes,updated_by)
  values(school,person,day,code,scheduled,worked,auth.uid()) on conflict(school_id,employee_id,work_date) do nothing returning * into item;
 elsif not explicit_minutes then
  update schools_private.employee_attendance a set status=code,updated_by=auth.uid(),
    updated_at=greatest(clock_timestamp(),a.updated_at+interval '1 microsecond')
  where a.school_id=school and a.employee_id=person and a.work_date=day and a.updated_at=revision returning * into item;
 else
  update schools_private.employee_attendance a set status=code,scheduled_work_minutes=scheduled,worked_minutes=worked,updated_by=auth.uid(),
    updated_at=greatest(clock_timestamp(),a.updated_at+interval '1 microsecond')
  where a.school_id=school and a.employee_id=person and a.work_date=day and a.updated_at=revision returning * into item;
 end if;
 if not found then raise exception 'Employee attendance changed; reload before saving' using errcode='40001';end if;
 perform schools_private.log_write(school,'employee_attendance.saved',person);
 return jsonb_build_object('employee_id',item.employee_id,'display_name',employee_name,'work_date',item.work_date,'status',item.status,
  'scheduled_work_minutes',item.scheduled_work_minutes,'worked_minutes',item.worked_minutes,'updated_at',item.updated_at);
end $$;

-- Retained holiday evidence never counts as work in the older payroll-draft preview.
create or replace function schools_private.attendance_payroll_preview_line(school uuid, person uuid, from_day date, until_day date, pay_currency text)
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
 select count(a.work_date), count(*) filter(where a.scheduled_work_minutes>0 and a.status<>'holiday'),
  count(*) filter(where a.status in ('absent','unpaid_leave')),
  coalesce(sum(a.scheduled_work_minutes) filter(where a.status<>'holiday'),0),
  coalesce(sum(a.scheduled_work_minutes) filter(where a.status in ('absent','unpaid_leave')),0),
  coalesce(jsonb_agg(e.work_date order by e.work_date) filter(where a.work_date is null),'[]'::jsonb),
  coalesce(jsonb_agg(e.work_date order by e.work_date) filter(where
    (a.status='present' and (a.scheduled_work_minutes=0 or a.worked_minutes is distinct from a.scheduled_work_minutes))
    or (a.status in ('paid_leave','absent','unpaid_leave') and a.scheduled_work_minutes=0)),'[]'::jsonb),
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

notify pgrst,'reload schema';
commit;
