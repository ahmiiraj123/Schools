begin;
create function public.schools_guardian_classes(p_school_id uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare result jsonb;
begin
 if not coalesce(schools_private.has_role(p_school_id,array['parent']::public.school_role[]),false) then
  raise exception 'Linked classes are unavailable' using errcode='42501';
 end if;
 with children as (
  select distinct st.class_id,st.id,st.display_name
  from schools_private.guardians g
  join public.school_students st on st.school_id=g.school_id and st.id=g.student_id
  where g.school_id=p_school_id and g.guardian_user_id=(select auth.uid()) and g.verified_at<=statement_timestamp()
   and st.class_id is not null
 ), grouped as (
  select c.class_id,jsonb_agg(jsonb_build_object('name',c.display_name) order by lower(c.display_name),c.id) pupils
  from children c group by c.class_id
 ), records as (
  select cl.id,cl.name,cl.academic_year,b.name branch,k.pupils,
   (select coalesce(jsonb_agg(s.name order by lower(s.name),s.id),'[]'::jsonb)
    from public.school_class_subjects x join public.school_subjects s on s.school_id=x.school_id and s.id=x.subject_id
    where x.school_id=p_school_id and x.class_id=cl.id) subjects
  from grouped k join public.school_classes cl on cl.school_id=p_school_id and cl.id=k.class_id
  left join public.school_branches b on b.school_id=cl.school_id and b.id=cl.branch_id
 )
 select coalesce(jsonb_agg(jsonb_build_object('id',r.id,'name',r.name,'academic_year',r.academic_year,
  'branch',r.branch,'children',r.pupils,'subjects',r.subjects) order by lower(r.name),r.id),'[]'::jsonb)
 into result from records r;
 return result;
end;
$$;
revoke all on function public.schools_guardian_classes(uuid) from public,anon,authenticated,service_role;
grant execute on function public.schools_guardian_classes(uuid) to authenticated;
commit;
