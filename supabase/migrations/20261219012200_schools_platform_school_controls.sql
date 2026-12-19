begin;
-- Explicitly selected, school-level operations metadata. This is not owner
-- impersonation and does not change any tenant RLS or account permissions.
create function public.schools_platform_school_controls(p_school_id uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare info record; readiness jsonb; branches jsonb; total_branches bigint; today date;
begin
 if not coalesce(schools_private.operator(),false) then
  raise exception 'Platform authorization and MFA required' using errcode='42501';
 end if;
 if p_school_id is null then raise exception 'Choose a school first' using errcode='22023';end if;
 select s.name,s.slug,s.status into info from public.schools s where s.id=p_school_id;
 if not found then raise exception 'School not found' using errcode='P0002';end if;
 today:=schools_private.membership_today();
 select count(*) into total_branches from public.school_branches b where b.school_id=p_school_id;
 select coalesce(jsonb_agg(jsonb_build_object('name',q.name) order by lower(q.name),q.id),'[]'::jsonb) into branches
 from (select b.name,b.id from public.school_branches b where b.school_id=p_school_id order by lower(b.name),b.id limit 50) q;
 select jsonb_build_object(
   'owner_count',count(distinct m.user_id) filter(where m.role='owner'),
   'confirmed_owner_count',count(distinct m.user_id) filter(where m.role='owner' and u.email_confirmed_at is not null
      and u.deleted_at is null and (u.banned_until is null or u.banned_until<=statement_timestamp())),
   'active_staff_count',count(distinct m.user_id) filter(where m.role not in('student','parent')),
   'active_plan',exists(select 1 from public.school_plan_assignments p where p.school_id=p_school_id
      and p.ended_at is null and p.starts_on<=today and p.ends_on>today),
   'plan_required',exists(select 1 from schools_private.membership_enforcement e where e.enabled),
   'workspace_entitled',schools_private.workspace_entitled(p_school_id),
   'pending_requests',(select count(*) from schools_private.plan_requests r where r.school_id=p_school_id and r.status='pending')
  ) into readiness
  from public.school_memberships m left join auth.users u on u.id=m.user_id and m.role='owner'
  where m.school_id=p_school_id and m.active and m.role not in('student','parent');
 return jsonb_build_object('school_id',p_school_id,'name',info.name,'slug',info.slug,'status',info.status,
  'branches',branches,'branch_count',total_branches,'features',schools_private.read_feature_flags(p_school_id),'access',readiness);
end $$;
revoke all on function public.schools_platform_school_controls(uuid) from public,anon,authenticated,service_role;
grant execute on function public.schools_platform_school_controls(uuid) to authenticated;

create or replace function schools_private.write_feature_flags(p_school_id uuid,p_features jsonb)
returns jsonb language plpgsql security definer set search_path='' as $$
declare result jsonb;school_status text;
begin
 if not schools_private.operator() then raise exception 'Platform authorization required' using errcode='42501'; end if;
 if p_features is null or jsonb_typeof(p_features)<>'object' then
   raise exception 'Expected a map of boolean feature flags' using errcode='22023';
 end if;
 if exists(select 1 from jsonb_each(p_features) f where f.key not in ('library','transport','inventory','visitors','canteen','hostel') or jsonb_typeof(f.value)<>'boolean') then
   raise exception 'Unsupported school feature or non-boolean value' using errcode='22023';
 end if;
 perform pg_advisory_xact_lock(hashtextextended('schools.features:'||p_school_id::text,0));
 -- Use the same row lock as school status changes and first-owner operations.
 select s.status into school_status from public.schools s where s.id=p_school_id for update;
 if not found then raise exception 'School missing' using errcode='22023';end if;
 if school_status='suspended' then raise exception 'Module changes are disabled for suspended schools' using errcode='42501';end if;
 insert into schools_private.feature_flags as f(school_id,library,transport,inventory,visitors,canteen,hostel)
 values(p_school_id,coalesce((p_features->>'library')::boolean,true),coalesce((p_features->>'transport')::boolean,true),coalesce((p_features->>'inventory')::boolean,true),coalesce((p_features->>'visitors')::boolean,true),coalesce((p_features->>'canteen')::boolean,true),coalesce((p_features->>'hostel')::boolean,true))
 on conflict(school_id) do update set
  library=coalesce((p_features->>'library')::boolean,f.library),
  transport=coalesce((p_features->>'transport')::boolean,f.transport),
  inventory=coalesce((p_features->>'inventory')::boolean,f.inventory),
  visitors=coalesce((p_features->>'visitors')::boolean,f.visitors),
  canteen=coalesce((p_features->>'canteen')::boolean,f.canteen),
  hostel=coalesce((p_features->>'hostel')::boolean,f.hostel)
 returning jsonb_build_object('library',f.library,'transport',f.transport,'inventory',f.inventory,'visitors',f.visitors,'canteen',f.canteen,'hostel',f.hostel) into result;
 perform schools_private.log_write(p_school_id,'school.features.update',p_school_id);
 return result;
end $$;

create or replace function schools_private.super_admin_activity(p_school_id uuid,
  p_limit integer,p_offset integer)
returns table(id bigint,school_id uuid,school_name text,action text,occurred_at timestamptz)
language plpgsql stable security definer set search_path='' as $body$
declare staff_activate text[] := array[
  'platform.membership.principal.activate','platform.membership.vice_principal.activate',
  'platform.membership.administrator.activate','platform.membership.receptionist.activate',
  'platform.membership.accountant.activate','platform.membership.hr_manager.activate',
  'platform.membership.teacher.activate','platform.membership.librarian.activate',
  'platform.membership.transport_manager.activate','platform.membership.driver.activate',
  'platform.membership.exam_officer.activate','platform.membership.support_staff.activate',
  'platform.membership.nurse.activate'];
staff_deactivate text[];
begin
  if not coalesce(schools_private.operator(),false) then
    raise exception 'Platform authorization required' using errcode='42501';
  end if;
  select array_agg(replace(allowed,'.activate','.deactivate')) into staff_deactivate
    from unnest(staff_activate) allowed;
  return query
  select a.id,a.school_id,s.name,case
    when a.action=any(staff_activate) then 'platform.staff.activate'
    when a.action=any(staff_deactivate) then 'platform.staff.deactivate'
    else a.action end,a.occurred_at
  from schools_private.audit_log a inner join public.schools s on s.id=a.school_id
  where (p_school_id is null or a.school_id=p_school_id)
    and (a.action in ('school.create','school.status.pending','school.status.active','school.status.suspended',
      'branch.save','settings.save','academic_year.save','term.save','school.features.update',
      'subscription.assigned','subscription.assign','subscription.requested','subscription.rejected','subscription.approve',
      'subscription.resume','subscription.approve_resume','subscription.upgrade','subscription.edit_dates','subscription.end',
      'platform.owner.assign_first','platform.owner.invite_reserved','platform.owner.invite_needs_review','platform.owner.invite_requested')
      or a.action=any(staff_activate) or a.action=any(staff_deactivate))
  order by a.occurred_at desc,a.id desc
  limit least(100,greatest(1,coalesce(p_limit,25)))
  offset least(100000,greatest(0,coalesce(p_offset,0)));
end
$body$;

notify pgrst,'reload schema';
commit;
