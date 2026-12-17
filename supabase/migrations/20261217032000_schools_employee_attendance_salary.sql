begin;
-- Explicit staff attendance register, not an inference from punches or leave requests.
create table schools_private.employee_attendance (
 school_id uuid not null,
 employee_id uuid not null,
 work_date date not null check (isfinite(work_date)),
 status text not null check (status in ('present','absent','paid_leave','unpaid_leave','holiday')),
 scheduled_work_minutes smallint not null check (scheduled_work_minutes between 0 and 1560),
 worked_minutes smallint check (worked_minutes between 0 and 1560),
 updated_at timestamptz not null default clock_timestamp(),
 updated_by uuid references auth.users(id) on delete set null,
 primary key (school_id,employee_id,work_date),
 foreign key (school_id,employee_id) references public.school_staff_directory(school_id,user_id) on delete restrict,
 check (status='present' or worked_minutes is null or worked_minutes=0),
 check (status not in ('absent','unpaid_leave') or scheduled_work_minutes>0),
 check (status<>'holiday' or scheduled_work_minutes=0)
);
create index employee_attendance_day_idx on schools_private.employee_attendance(school_id,work_date,employee_id);

-- Active teachers continue using teacher_pay_rules. This table is for other employees.
create table schools_private.employee_salary_rules (
 school_id uuid not null,
 employee_id uuid not null,
 membership_role public.school_role not null check (membership_role not in ('teacher','student','parent')),
 basis text not null check (basis in ('monthly','per_day','per_hour')),
 rate_minor bigint not null check (rate_minor between 1 and 1000000000000),
 currency text not null references schools_private.fee_currencies(code),
 updated_at timestamptz not null default clock_timestamp(),
 primary key (school_id,employee_id),
 foreign key (school_id,employee_id,membership_role) references public.school_memberships(school_id,user_id,role) on delete restrict
);
alter table schools_private.employee_attendance enable row level security;
alter table schools_private.employee_salary_rules enable row level security;
revoke all on schools_private.employee_attendance,schools_private.employee_salary_rules from public,anon,authenticated,service_role;

create function schools_private.employee_register_date(v text) returns date
language plpgsql immutable strict set search_path='' as $$
begin
 if v !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' then raise exception 'Invalid attendance date' using errcode='22023';end if;
 return v::date;
exception when data_exception then raise exception 'Invalid attendance date' using errcode='22023';
end $$;
create function schools_private.employee_register_int(v text, minimum integer, maximum integer) returns integer
language plpgsql immutable strict set search_path='' as $$
begin
 if v !~ '^[0-9]{1,9}$' or v::numeric not between minimum and maximum then
  raise exception 'Invalid attendance quantity or pagination' using errcode='22023';
 end if;
 return v::integer;
end $$;
create function schools_private.employee_register_revision(v text) returns timestamptz
language plpgsql stable strict set search_path='' as $$
begin
 if v !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}(\.[0-9]{1,6})?(Z|[+-][0-9]{2}:[0-9]{2})$' then
  raise exception 'Invalid register revision' using errcode='22023';
 end if;
 return v::timestamptz;
exception when data_exception then raise exception 'Invalid register revision' using errcode='22023';
end $$;
revoke all on function schools_private.employee_register_date(text),schools_private.employee_register_int(text,integer,integer),
 schools_private.employee_register_revision(text) from public,anon,authenticated,service_role;

create function schools_private.employee_attendance_action(school uuid, action text, input jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare person uuid; from_day date; until_day date; day date; code text; term text; amount integer; skip integer;
 scheduled integer; worked integer; revision timestamptz; item schools_private.employee_attendance%rowtype; employee_name text;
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
 if not(input ?& array['employee_id','work_date','status','scheduled_work_minutes','updated_at']) then
  raise exception 'Missing attendance fields' using errcode='22023';
 end if;
 day:=schools_private.employee_register_date(input->>'work_date');
 code:=input->>'status';
 scheduled:=schools_private.employee_register_int(input->>'scheduled_work_minutes',0,1560);
 worked:=schools_private.employee_register_int(input->>'worked_minutes',0,1560);
 revision:=schools_private.employee_register_revision(input->>'updated_at');
 if person is null or day is null or code is null or code not in ('present','absent','paid_leave','unpaid_leave','holiday') or scheduled is null
  or (code<>'present' and coalesce(worked,0)<>0) or (code in ('absent','unpaid_leave') and scheduled=0) or (code='holiday' and scheduled<>0) then
  raise exception 'Invalid employee status or minutes' using errcode='22023';
 end if;
 select d.display_name into employee_name from public.school_staff_directory d
 join public.school_memberships m on m.school_id=d.school_id and m.user_id=d.user_id and m.role=d.staff_role and m.active
 where d.school_id=school and d.user_id=person for share of d,m;
 if not found then raise exception 'Active staff directory entry not found' using errcode='22023';end if;
 if revision is null then
  insert into schools_private.employee_attendance(school_id,employee_id,work_date,status,scheduled_work_minutes,worked_minutes,updated_by)
  values(school,person,day,code,scheduled,worked,auth.uid()) on conflict(school_id,employee_id,work_date) do nothing returning * into item;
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

create function schools_private.employee_salary_action(school uuid, person uuid, action text, input jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare staff public.school_role; assigned schools_private.employee_salary_rules%rowtype; legacy jsonb; revision timestamptz;
 requested_basis text; requested_currency text; amount bigint; school_currency text;
begin
 if auth.uid() is null or not coalesce(schools_private.payroll_manager(school),false)
  or (action='save' and (person=auth.uid() or not coalesce(schools_private.has_role(school,array['owner','administrator']::public.school_role[]),false))) then
  raise exception 'Employee salary access required' using errcode='42501';
 end if;
 if action is null or action not in ('read','save') or jsonb_typeof(input) is distinct from 'object' then
  raise exception 'Invalid employee salary action' using errcode='22023';
 end if;
 if action='save' then
  select m.role into staff from public.school_memberships m where m.school_id=school and m.user_id=person and m.active and m.role not in ('student','parent')
  order by (m.role='teacher') desc,m.role limit 1 for update;
 else
  select m.role into staff from public.school_memberships m where m.school_id=school and m.user_id=person and m.active and m.role not in ('student','parent')
  order by (m.role='teacher') desc,m.role limit 1;
 end if;
 if staff is null then raise exception 'Active school employee not found' using errcode='22023';end if;
 if action='save' then
  if not(input ?& array['basis','currency','rate_minor','updated_at']) then raise exception 'Missing salary fields' using errcode='22023';end if;
  revision:=schools_private.employee_register_revision(input->>'updated_at');
  requested_basis:=input->>'basis';requested_currency:=upper(btrim(input->>'currency'));
  amount:=schools_private.pay_rule_amount(input->'rate_minor',1);
  if requested_basis is null or (requested_basis not in ('monthly','per_day','per_hour') and not(staff='teacher' and requested_basis='per_period'))
   or not exists(select from schools_private.fee_currencies c where c.code=requested_currency) then
   raise exception 'Choose a salary basis, supported currency and positive rate' using errcode='22023';
  end if;
 end if;
 if staff='teacher' then
  legacy:=schools_private.teacher_pay_rule(school,person);
  if action='save' then
   if (legacy->>'updated_at')::timestamptz is distinct from revision then
    raise exception 'Employee salary changed; reload before saving' using errcode='40001';
   end if;
   legacy:=schools_private.save_teacher_pay_rule(school,person,requested_basis,amount,requested_currency);
  end if;
  return legacy||jsonb_build_object('source','teacher');
 end if;
 select c.code into school_currency from public.school_settings s join schools_private.fee_currencies c on c.code=s.currency where s.school_id=school;
 if action='read' then
  select * into assigned from schools_private.employee_salary_rules r where r.school_id=school and r.employee_id=person;
 elsif revision is null then
  insert into schools_private.employee_salary_rules(school_id,employee_id,membership_role,basis,rate_minor,currency)
  values(school,person,staff,requested_basis,amount,requested_currency) on conflict(school_id,employee_id) do nothing returning * into assigned;
 else
  update schools_private.employee_salary_rules r set membership_role=staff,basis=requested_basis,rate_minor=amount,currency=requested_currency,
   updated_at=greatest(clock_timestamp(),r.updated_at+interval '1 microsecond')
  where r.school_id=school and r.employee_id=person and r.updated_at=revision returning * into assigned;
 end if;
 if action='save' then
  if assigned.employee_id is null then raise exception 'Employee salary changed; reload before saving' using errcode='40001';end if;
  perform schools_private.log_write(school,'payroll.employee_salary_saved',person);
 end if;
 return jsonb_build_object('configured',assigned.employee_id is not null,'basis',assigned.basis,'currency',assigned.currency,
  'minor_digits',(select c.digits from schools_private.fee_currencies c where c.code=assigned.currency),'rate_minor',assigned.rate_minor,
  'updated_at',assigned.updated_at,'source','employee','school_currency',school_currency);
end $$;

create function public.schools_employee_attendance(p_school_id uuid,p_action text default 'list',p_input jsonb default '{}') returns jsonb
language sql security invoker set search_path='' as $$
 select schools_private.employee_attendance_action(p_school_id,p_action,p_input)
$$;
create function public.schools_employee_salary(p_school_id uuid,p_employee_id uuid,p_action text default 'read',p_input jsonb default '{}') returns jsonb
language sql security invoker set search_path='' as $$
 select schools_private.employee_salary_action(p_school_id,p_employee_id,p_action,p_input)
$$;
revoke all on function schools_private.employee_attendance_action(uuid,text,jsonb),schools_private.employee_salary_action(uuid,uuid,text,jsonb),
 public.schools_employee_attendance(uuid,text,jsonb),public.schools_employee_salary(uuid,uuid,text,jsonb) from public,anon,authenticated,service_role;
grant execute on function schools_private.employee_attendance_action(uuid,text,jsonb),schools_private.employee_salary_action(uuid,uuid,text,jsonb),
 public.schools_employee_attendance(uuid,text,jsonb),public.schools_employee_salary(uuid,uuid,text,jsonb) to authenticated;
notify pgrst,'reload schema';
commit;
