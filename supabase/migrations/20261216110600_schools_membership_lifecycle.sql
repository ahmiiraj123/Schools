create table schools_private.plan_requests (
 id uuid primary key default gen_random_uuid(),
 school_id uuid not null references public.schools(id),
 plan_id uuid not null references schools_private.subscription_plans(id),
 requested_by uuid not null, requested_at timestamptz not null default now(),
 status text not null default 'pending' check(status in ('pending','approved','rejected')),
 decided_by uuid, decided_at timestamptz
);
alter table schools_private.plan_requests enable row level security;
create unique index schools_one_pending_plan on schools_private.plan_requests(school_id) where status='pending';
alter table public.school_plan_assignments add column ended_at timestamptz;
create function schools_private.membership_today() returns date language sql stable set search_path='' as $$select (now() at time zone 'UTC')::date$$;
create function schools_private.membership_gate() returns jsonb language sql stable security definer set search_path='' as $$
 select coalesce(jsonb_agg(jsonb_build_object('school_id',s.id,'school_name',s.name,'role',m.role,
 'access_allowed',coalesce(a.starts_on<=schools_private.membership_today(),false),'state',case when a.starts_on<=schools_private.membership_today() then 'active'
 when r.status='pending' then 'pending' when a.id is not null then 'scheduled' when r.status='rejected' then 'rejected'
 when exists(select 1 from public.school_plan_assignments past where past.school_id=s.id) then 'ended' else 'none' end,
 'assignment',to_jsonb(a),'request',case when m.role='owner' then to_jsonb(r)-'requested_by'-'decided_by' else null end,
 'can_request',m.role='owner' and a.id is null and coalesce(r.status<>'pending',true),
 'plans',case when m.role='owner' then (select coalesce(jsonb_agg(to_jsonb(p)-'updated_at' order by p.price_minor,p.name),'[]') from schools_private.subscription_plans p where p.status='active') else '[]'::jsonb end) order by s.name),'[]')
 from (select distinct on (member.school_id) member.* from public.school_memberships member
       where member.user_id=(select auth.uid()) and member.active
       order by member.school_id,(member.role='owner') desc,member.role) m
 join public.schools s on s.id=m.school_id and s.status='active'
 left join lateral(select x.* from public.school_plan_assignments x where x.school_id=s.id and x.ended_at is null and x.ends_on>schools_private.membership_today() order by x.starts_on,x.id limit 1) a on true
 left join lateral(select x.* from schools_private.plan_requests x where x.school_id=s.id order by x.requested_at desc,x.id limit 1) r on true
 where m.user_id=(select auth.uid()) and m.active
$$;
create function schools_private.request_membership(p_school_id uuid,p_plan_id uuid) returns jsonb language plpgsql security definer set search_path='' as $$
declare r schools_private.plan_requests;
begin
 perform 1 from public.schools where id=p_school_id and status='active' for update;
 if not found or not exists(select 1 from public.school_memberships where school_id=p_school_id and active and user_id=auth.uid() and role='owner') then raise exception 'School owner access required' using errcode='42501'; end if;
 if exists(select 1 from public.school_plan_assignments where school_id=p_school_id and ended_at is null and ends_on>schools_private.membership_today()) then raise exception 'School already has an active or scheduled membership' using errcode='22023'; end if;
 perform 1 from schools_private.subscription_plans where id=p_plan_id and status='active' for share;
 if not found then raise exception 'Select an active membership plan' using errcode='22023'; end if;
 select * into r from schools_private.plan_requests where school_id=p_school_id and status='pending';
 if found then
   if r.plan_id<>p_plan_id then raise exception 'A membership request is already pending' using errcode='22023'; end if;
 else
   insert into schools_private.plan_requests(school_id,plan_id,requested_by) values(p_school_id,p_plan_id,auth.uid()) returning * into r;
   perform schools_private.log_write(p_school_id,'subscription.requested',r.id);
 end if;
 return to_jsonb(r)-'requested_by'-'decided_by';
end $$;
create function schools_private.admin_membership_requests() returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
 if not schools_private.operator() then raise exception 'Platform authorization required' using errcode='42501'; end if;
 return (select coalesce(jsonb_agg(jsonb_build_object('id',r.id,'school_id',r.school_id,'school_name',s.name,'plan_id',r.plan_id,'plan_name',p.name,'requested_at',r.requested_at,'status',r.status) order by r.requested_at),'[]')
 from schools_private.plan_requests r join public.schools s on s.id=r.school_id join schools_private.subscription_plans p on p.id=r.plan_id where r.status='pending');
end $$;
create function schools_private.admin_manage_membership(p_school_id uuid,p_action text,p_plan_id uuid,p_starts_on date,p_ends_on date,p_request_id uuid,p_assignment_id uuid) returns jsonb language plpgsql security definer set search_path='' as $$
declare a public.school_plan_assignments; p schools_private.subscription_plans; r schools_private.plan_requests;
 today date:=schools_private.membership_today();
begin
 if not schools_private.operator() then raise exception 'Platform authorization required' using errcode='42501'; end if;
 perform 1 from public.schools where id=p_school_id and status='active' for update;
 if not found then raise exception 'School not active' using errcode='22023'; end if;
 if p_action in ('approve','reject') then
   select * into r from schools_private.plan_requests where id=p_request_id and school_id=p_school_id and status='pending' for update;
   if not found then raise exception 'Pending request not found' using errcode='22023'; end if;
   if p_action='reject' then
     update schools_private.plan_requests set status='rejected',decided_by=auth.uid(),decided_at=now() where id=r.id returning * into r;
     perform schools_private.log_write(p_school_id,'subscription.rejected',r.id);
     return to_jsonb(r)-'requested_by'-'decided_by';
   end if;
   p_plan_id:=r.plan_id;
 end if;
 if p_action in ('upgrade','edit_dates','end') then
   select * into a from public.school_plan_assignments where school_id=p_school_id and ended_at is null and ends_on>today
     and (id=p_assignment_id or (p_assignment_id is null and starts_on<=today))
     order by starts_on,id limit 1 for update;
   if not found then raise exception 'Active or scheduled membership not found' using errcode='22023'; end if;
 end if;
 if p_action in ('assign','approve','upgrade') then
   select * into p from schools_private.subscription_plans where id=p_plan_id and status='active' for share;
   if not found then raise exception 'Plan not active' using errcode='22023'; end if;
 end if;
 if p_action in ('assign','approve') then
   p_starts_on:=coalesce(p_starts_on,today);
   p_ends_on:=coalesce(p_ends_on,(p_starts_on+case p.billing_interval when 'annual' then interval '1 year' when 'yearly' then interval '1 year' when 'year' then interval '1 year' else interval '1 month' end)::date);
   insert into public.school_plan_assignments(school_id,plan_id,plan_name,billing_interval,price_minor,currency,features,starts_on,ends_on,trial)
   values(p_school_id,p.id,p.name,p.billing_interval,p.price_minor,p.currency,p.features,p_starts_on,p_ends_on,false) returning * into a;
 elsif p_action='upgrade' then
   update public.school_plan_assignments set plan_id=p.id,plan_name=p.name,billing_interval=p.billing_interval,
      price_minor=p.price_minor,currency=p.currency,features=p.features where id=a.id returning * into a;
 elsif p_action='edit_dates' then
   if p_starts_on is null or p_ends_on is null or p_ends_on<=today then raise exception 'Select valid membership dates' using errcode='22023'; end if;
   update public.school_plan_assignments set starts_on=p_starts_on,ends_on=p_ends_on where id=a.id returning * into a;
 elsif p_action='end' then
   update public.school_plan_assignments set ended_at=now() where id=a.id returning * into a;
 else raise exception 'Unknown membership action' using errcode='22023';
 end if;
 if p_action='approve' then
   update schools_private.plan_requests set status='approved',decided_by=auth.uid(),decided_at=now() where id=r.id;
 elsif p_action='assign' then
   update schools_private.plan_requests set status=case when plan_id=a.plan_id then 'approved' else 'rejected' end,decided_by=auth.uid(),decided_at=now()
      where school_id=p_school_id and status='pending';
 end if;
 perform schools_private.log_write(p_school_id,'subscription.'||p_action,a.id);
 return to_jsonb(a);
end $$;
create function schools_private.no_overlapping_plan() returns trigger language plpgsql security definer set search_path='' as $$
begin
 if not isfinite(new.starts_on) or not isfinite(new.ends_on) or new.starts_on>=new.ends_on then raise exception 'Invalid membership dates' using errcode='22023'; end if;
 perform 1 from public.schools where id=new.school_id for update;
 if (tg_op='INSERT' or new.starts_on is distinct from old.starts_on or new.school_id is distinct from old.school_id)
 and exists(select 1 from public.school_plan_assignments x where x.school_id=new.school_id and x.id<>new.id
   and x.starts_on >= date_trunc('month',new.starts_on)::date
   and x.starts_on < (date_trunc('month',new.starts_on)+interval '1 month')::date)
 then raise exception 'Only one membership start is allowed per calendar month; upgrade the existing membership or start next month' using errcode='22023'; end if;
 if new.ended_at is null and exists(select 1 from public.school_plan_assignments x
   where x.school_id=new.school_id and x.id<>new.id and x.ended_at is null and x.starts_on<new.ends_on and x.ends_on>new.starts_on)
 then raise exception 'Assignment overlaps existing entitlement' using errcode='22023'; end if;
 return new;
end $$;
create trigger schools_no_overlapping_plan before insert or update of starts_on,ends_on,ended_at,school_id
on public.school_plan_assignments for each row execute function schools_private.no_overlapping_plan();
create function public.schools_membership_gate() returns jsonb language sql stable set search_path='' as $$ select schools_private.membership_gate() $$;
create function public.schools_request_membership(p_school_id uuid,p_plan_id uuid) returns jsonb language sql set search_path='' as $$ select schools_private.request_membership(p_school_id,p_plan_id) $$;
create function public.schools_admin_membership_requests() returns jsonb language sql stable set search_path='' as $$ select schools_private.admin_membership_requests() $$;
create function public.schools_admin_manage_membership(p_school_id uuid,p_action text,p_plan_id uuid default null,p_starts_on date default null,p_ends_on date default null,p_request_id uuid default null,p_assignment_id uuid default null) returns jsonb language sql set search_path='' as $$ select schools_private.admin_manage_membership(p_school_id,p_action,p_plan_id,p_starts_on,p_ends_on,p_request_id,p_assignment_id) $$;
revoke all on function schools_private.membership_gate(),schools_private.request_membership(uuid,uuid),schools_private.admin_membership_requests(),schools_private.admin_manage_membership(uuid,text,uuid,date,date,uuid,uuid),schools_private.no_overlapping_plan(),schools_private.membership_today() from public,anon;
revoke all on function public.schools_membership_gate(),public.schools_request_membership(uuid,uuid),public.schools_admin_membership_requests(),public.schools_admin_manage_membership(uuid,text,uuid,date,date,uuid,uuid) from public,anon;
grant execute on function public.schools_membership_gate(),public.schools_request_membership(uuid,uuid),public.schools_admin_membership_requests(),public.schools_admin_manage_membership(uuid,text,uuid,date,date,uuid,uuid),schools_private.membership_gate(),schools_private.request_membership(uuid,uuid),schools_private.admin_membership_requests(),schools_private.admin_manage_membership(uuid,text,uuid,date,date,uuid,uuid) to authenticated;
create or replace function schools_private.schools_assign_plan(p_school_id uuid,p_plan_id uuid,p_starts_on date,p_ends_on date,p_trial boolean)
returns uuid language plpgsql security definer set search_path='' as $$
declare v_plan schools_private.subscription_plans; v_id uuid;
begin
 if not schools_private.operator() then raise exception 'Platform authorization required' using errcode='42501'; end if;
 if p_trial is null or p_starts_on is null or p_ends_on is null or not isfinite(p_starts_on) or not isfinite(p_ends_on) or p_ends_on<=p_starts_on
 then raise exception 'Invalid assignment dates or trial flag' using errcode='22023'; end if;
 perform 1 from public.schools where id=p_school_id and status='active' for update;
 if not found then raise exception 'School not active' using errcode='22023'; end if;
 select id into v_id from public.school_plan_assignments where school_id=p_school_id and plan_id=p_plan_id
   and starts_on=p_starts_on and ends_on=p_ends_on and trial=p_trial and ended_at is null;
 if found then return v_id; end if;
 if exists(select 1 from public.school_plan_assignments a where a.school_id=p_school_id and a.ended_at is null and a.starts_on<p_ends_on and a.ends_on>p_starts_on)
 then raise exception 'Assignment overlaps existing entitlement' using errcode='22023'; end if;
 select * into v_plan from schools_private.subscription_plans where id=p_plan_id and status='active' for share;
 if not found then raise exception 'Plan not active' using errcode='22023'; end if;
 insert into public.school_plan_assignments(school_id,plan_id,plan_name,billing_interval,price_minor,currency,features,starts_on,ends_on,trial)
 values(p_school_id,v_plan.id,v_plan.name,v_plan.billing_interval,v_plan.price_minor,v_plan.currency,v_plan.features,p_starts_on,p_ends_on,p_trial)
 returning id into v_id;
 perform schools_private.log_write(p_school_id,'subscription.assigned',v_id);
 return v_id;
end $$;

-- Enable only after the new frontend and the affected schools' access are verified.
create table schools_private.membership_enforcement (
 singleton boolean primary key default true check(singleton), enabled boolean not null default false
);
alter table schools_private.membership_enforcement enable row level security;
insert into schools_private.membership_enforcement default values;
create function schools_private.workspace_entitled(tenant uuid) returns boolean language sql stable security definer set search_path='' as $$
 select auth.uid() is not null and (
   not exists(select 1 from schools_private.membership_enforcement where enabled)
   or exists(select 1 from public.school_plan_assignments p where p.school_id=tenant and p.ended_at is null
     and p.starts_on<=schools_private.membership_today() and p.ends_on>schools_private.membership_today())
 );
$$;
revoke all on function schools_private.workspace_entitled(uuid) from public,anon;
grant execute on function schools_private.workspace_entitled(uuid) to authenticated;
create or replace function schools_private.has_role(tenant uuid, roles public.school_role[] default null)
returns boolean language sql stable security definer set search_path = ''
as $$ select schools_private.workspace_entitled(tenant) and exists(
 select 1 from public.school_memberships m join public.schools s on s.id=m.school_id
 where m.school_id=tenant and m.user_id=(select auth.uid()) and m.active and s.status='active' and (roles is null or m.role=any(roles))
); $$;
do $$
declare t record;
begin
 for t in select c.relname from pg_class c join pg_attribute a on a.attrelid=c.oid and a.attname='school_id' and not a.attisdropped
  where c.relnamespace='public'::regnamespace and c.relkind in ('r','p') and c.relrowsecurity
    and c.relname not in ('school_memberships','school_plan_assignments')
 loop
  execute format('create policy schools_workspace_plan_required on public.%I as restrictive for all to authenticated using (schools_private.workspace_entitled(school_id)) with check (schools_private.workspace_entitled(school_id))',t.relname);
 end loop;
end $$;

