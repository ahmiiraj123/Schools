CREATE OR REPLACE FUNCTION schools_private.no_overlapping_plan()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
 if not isfinite(new.starts_on) or not isfinite(new.ends_on) or new.starts_on>=new.ends_on then raise exception 'Invalid membership dates' using errcode='22023'; end if;
 perform 1 from public.schools where id=new.school_id for update;
 if (tg_op='INSERT' or new.starts_on is distinct from old.starts_on or new.school_id is distinct from old.school_id)
 and exists(select 1 from public.school_plan_assignments x where x.school_id=new.school_id and x.id<>new.id
   and (x.ended_at is null or (x.ended_at at time zone 'UTC')::date>=x.starts_on)
   and x.starts_on >= date_trunc('month',new.starts_on)::date
   and x.starts_on < (date_trunc('month',new.starts_on)+interval '1 month')::date)
 then raise exception 'Only one membership start is allowed per calendar month; upgrade the existing membership or start next month' using errcode='22023'; end if;
 if new.ended_at is null and exists(select 1 from public.school_plan_assignments x
   where x.school_id=new.school_id and x.id<>new.id and x.ended_at is null and x.starts_on<new.ends_on and x.ends_on>new.starts_on)
 then raise exception 'Assignment overlaps existing entitlement' using errcode='22023'; end if;
 return new;
end $function$
;
CREATE OR REPLACE FUNCTION schools_private.admin_manage_membership(p_school_id uuid, p_action text, p_plan_id uuid, p_starts_on date, p_ends_on date, p_request_id uuid, p_assignment_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare a public.school_plan_assignments; p schools_private.subscription_plans; r schools_private.plan_requests;
 today date:=schools_private.membership_today();
begin
 if not schools_private.operator() then raise exception 'Platform authorization required' using errcode='42501'; end if;
 perform 1 from public.schools where id=p_school_id and status='active' for update;
 if not found then raise exception 'School not active' using errcode='22023'; end if;
 if p_action in ('approve','approve_resume','reject') then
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
 if p_action in ('resume','approve_resume') then
   if p_starts_on is not null or p_ends_on is not null then raise exception 'Resuming preserves the original membership dates' using errcode='22023'; end if;
   select * into a from public.school_plan_assignments where id=p_assignment_id and school_id=p_school_id
     and ended_at is not null and (ended_at at time zone 'UTC')::date>=starts_on
     and starts_on>=date_trunc('month',today)::date and starts_on<=today and ends_on>today
     for update;
   if not found then raise exception 'Choose an ended membership that started this month and is still within its original term' using errcode='22023'; end if;
   p_plan_id:=coalesce(p_plan_id,a.plan_id);
 end if;
 if p_action in ('assign','approve','upgrade','resume','approve_resume') then
   select * into p from schools_private.subscription_plans where id=p_plan_id and status='active' for share;
   if not found then raise exception 'Plan not active' using errcode='22023'; end if;
 end if;
 if p_action in ('assign','approve') then
   p_starts_on:=coalesce(p_starts_on,today);
   p_ends_on:=coalesce(p_ends_on,(p_starts_on+case p.billing_interval when 'annual' then interval '1 year' when 'yearly' then interval '1 year' when 'year' then interval '1 year' else interval '1 month' end)::date);
   insert into public.school_plan_assignments(school_id,plan_id,plan_name,billing_interval,price_minor,currency,features,starts_on,ends_on,trial)
   values(p_school_id,p.id,p.name,p.billing_interval,p.price_minor,p.currency,p.features,p_starts_on,p_ends_on,false) returning * into a;
 elsif p_action in ('resume','approve_resume') then
   update public.school_plan_assignments set ended_at=null,plan_id=p.id,plan_name=p.name,billing_interval=p.billing_interval,
      price_minor=p.price_minor,currency=p.currency,features=p.features where id=a.id returning * into a;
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
 if p_action in ('approve','approve_resume') then
   update schools_private.plan_requests set status='approved',decided_by=auth.uid(),decided_at=now() where id=r.id;
 elsif p_action='assign' then
   update schools_private.plan_requests set status=case when plan_id=a.plan_id then 'approved' else 'rejected' end,decided_by=auth.uid(),decided_at=now()
      where school_id=p_school_id and status='pending';
 end if;
 perform schools_private.log_write(p_school_id,'subscription.'||p_action,a.id);
 return to_jsonb(a);
end $function$
;
CREATE OR REPLACE FUNCTION schools_private.admin_membership_requests()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
 if not schools_private.operator() then raise exception 'Platform authorization required' using errcode='42501'; end if;
 return (select coalesce(jsonb_agg(jsonb_build_object('id',r.id,'school_id',r.school_id,'school_name',s.name,'plan_id',r.plan_id,'plan_name',p.name,'requested_at',r.requested_at,'status',r.status,'resume_assignment',res.assignment) order by r.requested_at),'[]')
 from schools_private.plan_requests r join public.schools s on s.id=r.school_id join schools_private.subscription_plans p on p.id=r.plan_id
 left join lateral (select jsonb_build_object('id',a.id,'starts_on',a.starts_on,'ends_on',a.ends_on,'ended_at',a.ended_at,'plan_id',a.plan_id,'plan_name',a.plan_name) as assignment
  from public.school_plan_assignments a where a.school_id=r.school_id and a.ended_at is not null
   and (a.ended_at at time zone 'UTC')::date>=a.starts_on and a.starts_on>=date_trunc('month',schools_private.membership_today())::date
   and a.starts_on<=schools_private.membership_today() and a.ends_on>schools_private.membership_today()
   and not exists(select 1 from public.school_plan_assignments b where b.school_id=a.school_id and b.ended_at is null
      and b.starts_on<a.ends_on and b.ends_on>a.starts_on)
  order by a.starts_on desc,a.id limit 1) res on true where r.status='pending');
end $function$
;

