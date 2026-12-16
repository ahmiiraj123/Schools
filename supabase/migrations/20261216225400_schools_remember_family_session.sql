begin;

create function schools_private.can_remember_family_session()
returns boolean language sql stable security definer set search_path='' as $$
 select (select auth.uid()) is not null
 and not exists(select from schools_private.platform_operators p where p.user_id=(select auth.uid()))
 and not exists(select from public.school_memberships m where m.user_id=(select auth.uid()) and m.role not in ('student','parent'))
 and exists(select from public.school_memberships m join public.schools s on s.id=m.school_id and s.status='active'
  where m.user_id=(select auth.uid()) and m.active and m.role in ('student','parent') and schools_private.workspace_entitled(m.school_id))
$$;
revoke all on function schools_private.can_remember_family_session() from public,anon,authenticated;
grant execute on function schools_private.can_remember_family_session() to authenticated;
create function public.schools_can_remember_family_session()
returns boolean language sql stable security invoker set search_path='' as $$
 select schools_private.can_remember_family_session()
$$;
revoke all on function public.schools_can_remember_family_session() from public,anon,authenticated;
grant execute on function public.schools_can_remember_family_session() to authenticated;

commit;
