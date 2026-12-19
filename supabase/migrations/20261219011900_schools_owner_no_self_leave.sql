begin;

-- Both the self-service RPC and the restrictive direct-insert policy use this guard.
-- An active owner may still review another employee's leave and manage the directory.
create or replace function schools_private.staff_leave_panel_allowed(tenant uuid)
returns boolean language sql stable security definer set search_path='' as $$
 select not coalesce(schools_private.has_role(tenant,array['owner']::public.school_role[]),false)
 and not (
  coalesce(schools_private.has_role(tenant,array['teacher']::public.school_role[]),false)
  and not coalesce(schools_private.has_role(tenant,array['owner','principal','vice_principal','administrator']::public.school_role[]),false)
  and exists(select from schools_private.teacher_panel_preferences p
   where p.school_id=tenant and p.teacher_user_id=(select auth.uid()) and not ('staff_leave'=any(p.panels)))
 )
$$;

commit;
