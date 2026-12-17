begin;
create table schools_private.pay_rule_templates (
 school_id uuid not null references public.schools(id) on delete cascade,
 id uuid not null default gen_random_uuid(),
 name text not null check (char_length(name) between 1 and 100),
 basis text not null check (basis in ('monthly','per_day','per_hour','per_period')),
 currency text not null references schools_private.fee_currencies(code),
 rate_minor bigint not null check (rate_minor between 1 and 1000000000000),
 deduction_day_minor bigint not null check (deduction_day_minor between 0 and 1000000000000),
 deduction_hour_minor bigint not null check (deduction_hour_minor between 0 and 1000000000000),
 active boolean not null default true,
 updated_at timestamptz not null default clock_timestamp(),
 primary key (school_id,id)
);
create unique index pay_rule_templates_school_name on schools_private.pay_rule_templates(school_id,lower(name));

create table schools_private.teacher_pay_template_assignments (
 school_id uuid not null,
 teacher_id uuid not null,
 teacher_role public.school_role generated always as ('teacher'::public.school_role) stored,
 template_id uuid not null,
 override_rate_minor bigint check (override_rate_minor between 1 and 1000000000000),
 updated_at timestamptz not null default clock_timestamp(),
 primary key (school_id,teacher_id),
 foreign key (school_id,teacher_id,teacher_role) references public.school_memberships(school_id,user_id,role) on delete restrict,
 foreign key (school_id,template_id) references schools_private.pay_rule_templates(school_id,id) on delete restrict
);
create index teacher_pay_template_assignments_template on schools_private.teacher_pay_template_assignments(school_id,template_id);
alter table schools_private.pay_rule_templates enable row level security;
alter table schools_private.teacher_pay_template_assignments enable row level security;
revoke all on schools_private.pay_rule_templates, schools_private.teacher_pay_template_assignments from public,anon,authenticated,service_role;

create function schools_private.pay_rule_amount(v jsonb, minimum bigint) returns bigint
language plpgsql immutable set search_path='' as $$
declare txt text:=v#>>'{}';
begin
 if txt is null or txt!~'^[0-9]{1,13}$' or txt::numeric not between minimum and 1000000000000 then
  raise exception 'Enter a valid amount in minor units' using errcode='22023';
 end if;
 return txt::bigint;
end $$;
create function schools_private.scaled_pay_deduction(amount bigint, effective_rate bigint, base_rate bigint) returns numeric
language sql immutable strict set search_path='' as $$
 select round(amount::numeric * effective_rate / base_rate)
$$;
create function schools_private.pay_rule_template_json(t schools_private.pay_rule_templates) returns jsonb
language sql stable set search_path='' as $$
 select (to_jsonb(t)-'school_id')||jsonb_build_object('minor_digits',c.digits)
 from schools_private.fee_currencies c where c.code=t.currency
$$;
revoke all on function schools_private.pay_rule_amount(jsonb,bigint),
 schools_private.scaled_pay_deduction(bigint,bigint,bigint),schools_private.pay_rule_template_json(schools_private.pay_rule_templates) from public,anon,authenticated,service_role;

create function schools_private.pay_rule_templates_action(p_school_id uuid,p_action text default 'list',
 p_id uuid default null,p_input jsonb default '{}') returns jsonb
language plpgsql security definer set search_path='' as $$
declare t schools_private.pay_rule_templates%rowtype; n text; b text; c text;
 rate bigint; daily bigint; hourly bigint; enabled boolean;
begin
 if not coalesce(schools_private.payroll_manager(p_school_id),false) then
  raise exception 'Payroll access required' using errcode='42501';
 end if;
 if p_action='list' then
  return coalesce((select jsonb_agg(schools_private.pay_rule_template_json(r) order by r.active desc,lower(r.name),r.id)
   from schools_private.pay_rule_templates r where r.school_id=p_school_id),'[]'::jsonb);
 end if;
 if p_action is distinct from 'save' or jsonb_typeof(p_input) is distinct from 'object' then
  raise exception 'Invalid pay rule action' using errcode='22023';
 end if;
 n:=btrim(p_input->>'name'); b:=p_input->>'basis'; c:=upper(btrim(p_input->>'currency'));
 if n is null or char_length(n) not between 1 and 100 or b is null or b not in ('monthly','per_day','per_hour','per_period')
   or not exists(select from schools_private.fee_currencies f where f.code=c)
   or (p_input?'active' and jsonb_typeof(p_input->'active') is distinct from 'boolean') then
  raise exception 'Choose a rule name, pay basis and supported currency' using errcode='22023';
 end if;
 rate:=schools_private.pay_rule_amount(p_input->'rate_minor',1);
 daily:=schools_private.pay_rule_amount(coalesce(nullif(p_input->'deduction_day_minor','null'::jsonb),'0'::jsonb),0);
 hourly:=schools_private.pay_rule_amount(coalesce(nullif(p_input->'deduction_hour_minor','null'::jsonb),'0'::jsonb),0);
 enabled:=coalesce((p_input->>'active')::boolean,true);
 if p_id is null then
  if p_input->>'updated_at' is not null then raise exception 'Invalid new rule revision' using errcode='22023'; end if;
  insert into schools_private.pay_rule_templates(school_id,name,basis,currency,rate_minor,deduction_day_minor,deduction_hour_minor,active)
  values(p_school_id,n,b,c,rate,daily,hourly,enabled) returning * into t;
 else
  select * into t from schools_private.pay_rule_templates r where r.school_id=p_school_id and r.id=p_id for update;
  if not found then raise exception 'Pay rule not found' using errcode='22023';end if;
  if t.updated_at is distinct from (p_input->>'updated_at')::timestamptz then
   raise exception 'Pay rule changed; reload before saving' using errcode='40001';
  end if;
  if (t.basis,t.currency) is distinct from (b,c) then raise exception 'Create a new rule to change pay basis or currency' using errcode='22023';end if;
  if exists(select from schools_private.teacher_pay_template_assignments a where a.school_id=p_school_id and a.template_id=p_id
   and greatest(schools_private.scaled_pay_deduction(daily,coalesce(a.override_rate_minor,rate),rate),
       schools_private.scaled_pay_deduction(hourly,coalesce(a.override_rate_minor,rate),rate))>1000000000000) then
   raise exception 'Scaled deduction exceeds the allowed maximum for an assigned teacher' using errcode='22023';
  end if;
  update schools_private.pay_rule_templates r set name=n,rate_minor=rate,deduction_day_minor=daily,deduction_hour_minor=hourly,
   active=enabled,updated_at=greatest(clock_timestamp(),r.updated_at+interval '1 microsecond')
  where r.school_id=p_school_id and r.id=p_id returning * into t;
 end if;
 perform schools_private.log_write(p_school_id,'payroll.rule_template_saved',t.id);
 return schools_private.pay_rule_template_json(t);
end $$;

create function schools_private.teacher_template_rule_action(p_school_id uuid,p_teacher_id uuid,p_action text default 'read',
 p_input jsonb default '{}') returns jsonb
language plpgsql security definer set search_path='' as $$
declare a schools_private.teacher_pay_template_assignments%rowtype; t schools_private.pay_rule_templates%rowtype;
 target uuid; over bigint; effective bigint;
begin
 if not coalesce(schools_private.payroll_manager(p_school_id),false)
  or (p_action='save' and (p_teacher_id=auth.uid() or not coalesce(schools_private.has_role(p_school_id,array['owner','administrator']::public.school_role[]),false))) then
  raise exception 'Payroll access required' using errcode='42501';
 end if;
 if p_action is null or p_action not in ('read','save') or jsonb_typeof(p_input) is distinct from 'object' then
  raise exception 'Invalid teacher pay rule action' using errcode='22023';
 end if;
 if p_action='save' then
  perform 1 from public.school_memberships m
  where m.school_id=p_school_id and m.user_id=p_teacher_id and m.role='teacher' and m.active for update;
  if not found then raise exception 'Active school teacher not found' using errcode='22023';end if;
 elsif not exists(select from public.school_memberships m where m.school_id=p_school_id and m.user_id=p_teacher_id and m.role='teacher' and m.active) then
  raise exception 'Active school teacher not found' using errcode='22023';
 end if;
 select * into a from schools_private.teacher_pay_template_assignments s where s.school_id=p_school_id and s.teacher_id=p_teacher_id;
 if p_action='save' then
  if not(p_input?'template_id') then raise exception 'Select a pay rule' using errcode='22023';end if;
  if a.updated_at is distinct from (p_input->>'updated_at')::timestamptz then
   raise exception 'Teacher pay assignment changed; reload before saving' using errcode='40001';
  end if;
  target:=(p_input->>'template_id')::uuid;
  if target is null then
   if p_input->>'override_rate_minor' is not null then raise exception 'Enter an override only with a template' using errcode='22023';end if;
   if a.template_id is not null then
    delete from schools_private.teacher_pay_template_assignments s where s.school_id=p_school_id and s.teacher_id=p_teacher_id;
    perform schools_private.log_write(p_school_id,'payroll.teacher_template_rule_cleared',p_teacher_id);
   end if;
   a:=null;
  else
   select * into t from schools_private.pay_rule_templates r where r.school_id=p_school_id and r.id=target for share;
   if not found or (not t.active and a.template_id is distinct from target) then
    raise exception 'Active school pay rule not found' using errcode='22023';
   end if;
   if t.updated_at is distinct from (p_input->>'template_updated_at')::timestamptz then
    raise exception 'Pay rule changed; reload before assigning' using errcode='40001';
   end if;
   if p_input->>'override_rate_minor' is not null then over:=schools_private.pay_rule_amount(p_input->'override_rate_minor',1);end if;
   effective:=coalesce(over,t.rate_minor);
   if greatest(schools_private.scaled_pay_deduction(t.deduction_day_minor,effective,t.rate_minor),
      schools_private.scaled_pay_deduction(t.deduction_hour_minor,effective,t.rate_minor))>1000000000000 then
    raise exception 'Scaled deduction exceeds the allowed maximum' using errcode='22023';
   end if;
   insert into schools_private.teacher_pay_template_assignments as s(school_id,teacher_id,template_id,override_rate_minor)
   values(p_school_id,p_teacher_id,target,over)
   on conflict(school_id,teacher_id) do update set template_id=excluded.template_id,override_rate_minor=excluded.override_rate_minor,
    updated_at=greatest(clock_timestamp(),s.updated_at+interval '1 microsecond') returning * into a;
   perform schools_private.log_write(p_school_id,'payroll.teacher_template_rule_saved',p_teacher_id);
  end if;
 end if;
 if a.template_id is null then
  return jsonb_build_object('configured',false,'updated_at',null,'legacy',schools_private.teacher_pay_rule(p_school_id,p_teacher_id));
 end if;
 if t.id is null then select * into t from schools_private.pay_rule_templates r where r.school_id=p_school_id and r.id=a.template_id;end if;
 effective:=coalesce(a.override_rate_minor,t.rate_minor);
 return jsonb_build_object('configured',true,'template_id',t.id,'template_name',t.name,'template_active',t.active,
  'basis',t.basis,'currency',t.currency,'minor_digits',(select c.digits from schools_private.fee_currencies c where c.code=t.currency),
  'rate_minor',effective,'override_rate_minor',a.override_rate_minor,
  'deduction_day_minor',schools_private.scaled_pay_deduction(t.deduction_day_minor,effective,t.rate_minor),
  'deduction_hour_minor',schools_private.scaled_pay_deduction(t.deduction_hour_minor,effective,t.rate_minor),
  'template_updated_at',t.updated_at,'updated_at',a.updated_at);
end $$;
create function public.schools_pay_rule_templates(p_school_id uuid,p_action text default 'list',
 p_id uuid default null,p_input jsonb default '{}') returns jsonb
language sql security invoker set search_path='' as $$
 select schools_private.pay_rule_templates_action(p_school_id,p_action,p_id,p_input)
$$;
create function public.schools_teacher_template_rule(p_school_id uuid,p_teacher_id uuid,p_action text default 'read',
 p_input jsonb default '{}') returns jsonb
language sql security invoker set search_path='' as $$
 select schools_private.teacher_template_rule_action(p_school_id,p_teacher_id,p_action,p_input)
$$;
revoke all on function schools_private.pay_rule_templates_action(uuid,text,uuid,jsonb),
 schools_private.teacher_template_rule_action(uuid,uuid,text,jsonb) from public,anon,authenticated,service_role;
grant execute on function schools_private.pay_rule_templates_action(uuid,text,uuid,jsonb),
 schools_private.teacher_template_rule_action(uuid,uuid,text,jsonb) to authenticated;
revoke all on function public.schools_pay_rule_templates(uuid,text,uuid,jsonb),
 public.schools_teacher_template_rule(uuid,uuid,text,jsonb) from public,anon,authenticated,service_role;
grant execute on function public.schools_pay_rule_templates(uuid,text,uuid,jsonb),
 public.schools_teacher_template_rule(uuid,uuid,text,jsonb) to authenticated;
commit;
