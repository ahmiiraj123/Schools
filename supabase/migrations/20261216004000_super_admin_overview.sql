begin;

create function schools_private.super_admin_overview()
returns jsonb language plpgsql stable security definer
set search_path='' as $body$
declare result jsonb;
begin
  if not coalesce(schools_private.operator(),false) then
    raise exception 'Platform authorization required' using errcode='42501';
  end if;
  with totals as (
    select count(*) as schools,
      count(*) filter (where status='active') as active,
      count(*) filter (where status='pending') as pending,
      count(*) filter (where status='suspended') as suspended
    from public.schools
  ), chosen as materialized (
    select s.id,s.name,s.slug,s.status,s.created_at from public.schools s
    order by s.created_at desc,s.id limit 50
  ), breakdown as (
    select count(*) as returned_count,
      coalesce(jsonb_agg(jsonb_build_object('id', c.id, 'name', c.name, 'slug', c.slug,
        'status', c.status, 'created_at', c.created_at,
        'active_staff',(select count(distinct m.user_id) from public.school_memberships m
          where m.school_id=c.id and m.active and m.role not in ('parent','student')),
        'student_count',(select count(*) from public.school_students st where st.school_id=c.id)
        ) order by c.created_at desc,c.id), '[]'::jsonb) as schools
    from chosen c
  )
  select jsonb_build_object('total_count',t.schools,'returned_count',b.returned_count,
    'totals',jsonb_build_object('schools',t.schools,'active',t.active,'pending',t.pending,'suspended',t.suspended),
    'schools',b.schools)
  into result from totals t cross join breakdown b;
  return result;
end
$body$;

create function schools_private.super_admin_activity(p_school_id uuid,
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
      'branch.save','settings.save','academic_year.save','term.save','subscription.assigned','platform.owner.assign_first')
      or a.action=any(staff_activate) or a.action=any(staff_deactivate))
  order by a.occurred_at desc,a.id desc
  limit least(100,greatest(1,coalesce(p_limit,25)))
  offset least(100000,greatest(0,coalesce(p_offset,0)));
end
$body$;

create function public.schools_super_admin_overview()
returns jsonb language sql stable security invoker set search_path='' as $wrapper$
  select schools_private.super_admin_overview();
$wrapper$;

create function public.schools_super_admin_activity(p_school_id uuid default null,
  p_limit integer default 25,p_offset integer default 0)
returns table(id bigint,school_id uuid,school_name text,action text,occurred_at timestamptz)
language sql stable security invoker set search_path='' as $wrapper$
  select * from schools_private.super_admin_activity(p_school_id,p_limit,p_offset);
$wrapper$;

revoke all on function schools_private.super_admin_overview() from public,anon,authenticated,service_role;
revoke all on function schools_private.super_admin_activity(uuid,integer,integer) from public,anon,authenticated,service_role;
grant execute on function schools_private.super_admin_overview() to authenticated;
grant execute on function schools_private.super_admin_activity(uuid,integer,integer) to authenticated;

revoke all on function public.schools_super_admin_overview() from public,anon,authenticated,service_role;
revoke all on function public.schools_super_admin_activity(uuid,integer,integer) from public,anon,authenticated,service_role;
grant execute on function public.schools_super_admin_overview() to authenticated;
grant execute on function public.schools_super_admin_activity(uuid,integer,integer) to authenticated;

commit;
