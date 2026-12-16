begin;

-- Keep the shared branch and subject catalogue predicate unchanged. The class
-- directory alone restricts a teacher to current canonical class links.
create function schools_private.class_catalog_read(t uuid,c uuid)
returns boolean language sql stable security definer set search_path='' as $$
 select case
  when not schools_private.has_role(t,array['teacher']::public.school_role[])
   then schools_private.catalog_read(t,c,null)
  when schools_private.has_role(t,array[
    'owner','principal','vice_principal','administrator','receptionist','exam_officer'
   ]::public.school_role[])
   then schools_private.catalog_read(t,c,null)
  else schools_private.academic_teacher(t,c)
   or (schools_private.has_role(t,array['student']::public.school_role[]) and exists(
    select 1 from public.school_students s
    where s.school_id=t and s.class_id=c and s.user_id=(select auth.uid())
   ))
 end
$$;
revoke all on function schools_private.class_catalog_read(uuid,uuid) from public,anon,authenticated;
grant execute on function schools_private.class_catalog_read(uuid,uuid) to authenticated;

alter policy classes_read on public.school_classes using (schools_private.class_catalog_read(school_id,id));

commit;
