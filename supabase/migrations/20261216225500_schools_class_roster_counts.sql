begin;

create function public.schools_class_roster_counts(p_school_id uuid,p_class_ids uuid[],p_branch_id uuid default null)
returns table(class_id uuid,student_count integer) language plpgsql stable security invoker set search_path='' as $$
declare manager boolean;
begin
 manager:=coalesce(schools_private.has_role(p_school_id,array['owner','principal','vice_principal','administrator']::public.school_role[]),false);
 if not manager and not coalesce(schools_private.has_role(p_school_id,array['teacher']::public.school_role[]),false) then
  raise exception 'Class roster counts are not available for this account' using errcode='42501';
 end if;
 if p_class_ids is null or cardinality(p_class_ids)>50 then
  raise exception 'Choose at most 50 classes' using errcode='22023';
 end if;
 return query
  select c.id,count(s.id)::integer
  from public.school_classes c
  left join public.school_students s on s.school_id=c.school_id and s.class_id=c.id
  where c.school_id=p_school_id and c.id=any(p_class_ids) and (p_branch_id is null or c.branch_id=p_branch_id)
   and (manager or schools_private.academic_teacher(p_school_id,c.id))
  group by c.id;
end $$;
revoke all on function public.schools_class_roster_counts(uuid,uuid[],uuid) from public,anon,authenticated;
grant execute on function public.schools_class_roster_counts(uuid,uuid[],uuid) to authenticated;

commit;
