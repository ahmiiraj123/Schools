begin;
create table schools_private.subscription_plans(
 id uuid primary key default gen_random_uuid(),
 name text not null check(char_length(trim(name)) between 1 and 120),
 billing_interval text not null check(billing_interval in ('monthly','yearly')),
 price_minor bigint not null check(price_minor between 0 and 1000000000000),
 currency text not null check(currency ~ '^[A-Z]{3}$'),
 features text[] not null check(cardinality(features)<=30 and array_position(features,null) is null),
 status text not null default 'draft' check(status in ('draft','active','archived')),
 updated_at timestamptz not null default now());
create unique index subscription_plan_name_idx on schools_private.subscription_plans(lower(name));
create table public.school_plan_assignments(
 id uuid primary key default gen_random_uuid(),
 school_id uuid not null references public.schools(id),
 plan_id uuid not null references schools_private.subscription_plans(id),
 plan_name text not null, billing_interval text not null,price_minor bigint not null,currency text not null,features text[] not null,
 starts_on date not null, ends_on date not null check(ends_on>starts_on), trial boolean not null,
 created_at timestamptz not null default now());
create index school_plan_assignments_dates on public.school_plan_assignments(school_id,starts_on,ends_on);
create table schools_private.subscription_plan_events(
 id bigint generated always as identity primary key, actor_id uuid not null, plan_id uuid not null references schools_private.subscription_plans(id),
 action text not null, occurred_at timestamptz not null default now());
alter table schools_private.subscription_plans enable row level security;
alter table schools_private.subscription_plan_events enable row level security;
alter table public.school_plan_assignments enable row level security;
revoke all on schools_private.subscription_plans,schools_private.subscription_plan_events,public.school_plan_assignments from public,anon,authenticated;
grant select on public.school_plan_assignments to authenticated;
create policy school_plan_owner_read on public.school_plan_assignments for select to authenticated using
 (schools_private.has_role(school_id,array['owner']::public.school_role[]));
create function public.schools_save_plan(p_name text,p_billing_interval text,p_price_minor bigint,p_currency text,p_features text[],p_plan_id uuid default null)
returns uuid language plpgsql security definer set search_path='' as $$
declare v_id uuid;
begin
 if not schools_private.operator() then raise exception 'Platform authorization required' using errcode='42501'; end if;
 if p_features is null or exists(select 1 from unnest(p_features) t(x) where char_length(trim(x)) not between 1 and 160) then
  raise exception 'Invalid features' using errcode='22023'; end if;
 if p_plan_id is null then
  insert into schools_private.subscription_plans(name,billing_interval,price_minor,currency,features)
   values(trim(p_name),p_billing_interval,p_price_minor,p_currency,p_features) returning id into v_id;
 else
  update schools_private.subscription_plans set name=trim(p_name),billing_interval=p_billing_interval,
   price_minor=p_price_minor,currency=p_currency,features=p_features,updated_at=now() where id=p_plan_id and status='draft' returning id into v_id;
  if not found then raise exception 'Only draft plans can be edited' using errcode='22023'; end if;
 end if;
 insert into schools_private.subscription_plan_events(actor_id,plan_id,action)
 values(auth.uid(),v_id,case when p_plan_id is null then 'plan.created' else 'plan.updated' end);
 return v_id;
end $$;
create function public.schools_set_plan_status(p_plan_id uuid,p_status text)
returns void language plpgsql security definer set search_path='' as $$
declare v_current text;
begin
 if not schools_private.operator() then raise exception 'Platform authorization required' using errcode='42501'; end if;
 select status into v_current from schools_private.subscription_plans where id=p_plan_id for update;
 if not found or p_status is null or p_status not in ('active','archived') then raise exception 'Invalid plan or status' using errcode='22023'; end if;
 if v_current=p_status then return; end if;
 if v_current='archived' or (p_status='active' and v_current<>'draft') then raise exception 'Invalid status transition' using errcode='22023'; end if;
 update schools_private.subscription_plans set status=p_status,updated_at=now() where id=p_plan_id;
 insert into schools_private.subscription_plan_events(actor_id,plan_id,action) values(auth.uid(),p_plan_id,'plan.'||p_status);
end $$;
create function public.schools_assign_plan(p_school_id uuid,p_plan_id uuid,p_starts_on date,p_ends_on date,p_trial boolean)
returns uuid language plpgsql security definer set search_path='' as $$
declare v_plan schools_private.subscription_plans; v_id uuid;
begin
 if not schools_private.operator() then raise exception 'Platform authorization required' using errcode='42501'; end if;
 if p_trial is null or p_starts_on is null or p_ends_on is null or not isfinite(p_starts_on) or not isfinite(p_ends_on) or p_ends_on<=p_starts_on
 then raise exception 'Invalid assignment dates or trial flag' using errcode='22023'; end if;
 perform 1 from public.schools where id=p_school_id and status='active' for update;
 if not found then raise exception 'School not active' using errcode='22023'; end if;
 select id into v_id from public.school_plan_assignments where school_id=p_school_id and plan_id=p_plan_id
   and starts_on=p_starts_on and ends_on=p_ends_on and trial=p_trial;
 if found then return v_id; end if;
 if exists(select 1 from public.school_plan_assignments a where a.school_id=p_school_id and a.starts_on<p_ends_on and a.ends_on>p_starts_on)
 then raise exception 'Assignment overlaps existing entitlement' using errcode='22023'; end if;
 select * into v_plan from schools_private.subscription_plans where id=p_plan_id and status='active' for share;
 if not found then raise exception 'Plan not active' using errcode='22023'; end if;
 insert into public.school_plan_assignments(school_id,plan_id,plan_name,billing_interval,price_minor,currency,features,starts_on,ends_on,trial)
 values(p_school_id,v_plan.id,v_plan.name,v_plan.billing_interval,v_plan.price_minor,v_plan.currency,v_plan.features,p_starts_on,p_ends_on,p_trial)
 returning id into v_id;
 perform schools_private.log_write(p_school_id,'subscription.assigned',v_id);
 return v_id;
end $$;
create function public.schools_list_plans()
returns table(id uuid,name text,billing_interval text,price_minor bigint,currency text,features text[],status text,updated_at timestamptz)
language plpgsql stable security definer set search_path='' as $$
begin
 if not schools_private.operator() then raise exception 'Platform authorization required' using errcode='42501'; end if;
 return query select p.id,p.name,p.billing_interval,p.price_minor,p.currency,p.features,p.status,p.updated_at
 from schools_private.subscription_plans p order by p.updated_at desc,p.id;
end $$;
create function public.schools_list_plan_assignments(p_school_id uuid)
returns setof public.school_plan_assignments language plpgsql stable security definer set search_path='' as $$
begin
 if not schools_private.operator() then raise exception 'Platform authorization required' using errcode='42501'; end if;
 return query select a.* from public.school_plan_assignments a where a.school_id=p_school_id order by a.starts_on desc,a.id;
end $$;
create function public.schools_current_plan(p_school_id uuid)
returns setof public.school_plan_assignments language sql stable security invoker set search_path='' as $$
 select a.* from public.school_plan_assignments a where a.school_id=p_school_id and a.starts_on<=current_date and current_date<a.ends_on;
$$;
revoke all on function public.schools_save_plan(text,text,bigint,text,text[],uuid), public.schools_set_plan_status(uuid,text),
 public.schools_assign_plan(uuid,uuid,date,date,boolean), public.schools_list_plans(), public.schools_list_plan_assignments(uuid),
 public.schools_current_plan(uuid) from public,anon,authenticated;
grant execute on function public.schools_save_plan(text,text,bigint,text,text[],uuid), public.schools_set_plan_status(uuid,text),
 public.schools_assign_plan(uuid,uuid,date,date,boolean), public.schools_list_plans(), public.schools_list_plan_assignments(uuid),
 public.schools_current_plan(uuid) to authenticated;
commit;
