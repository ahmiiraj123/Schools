begin;

create function schools_private.create_subject_with_classes(p_school_id uuid,p_name text,p_class_ids uuid[],p_branch_id uuid)
returns uuid language plpgsql security definer set search_path='' as $$
declare new_id uuid; linked_count integer;
begin
 if not coalesce(schools_private.academic_lead(p_school_id),false) then
  raise exception 'Subject management unavailable' using errcode='42501';
 end if;
 if p_name is null or length(btrim(p_name)) not between 1 and 100 or cardinality(p_class_ids) is null
  or cardinality(p_class_ids)>250 or cardinality(p_class_ids)<>(select count(distinct id) from unnest(p_class_ids) id)
  or (p_branch_id is not null and not exists(select from public.school_branches b where b.school_id=p_school_id and b.id=p_branch_id)) then
  raise exception 'Invalid subject name or class selection' using errcode='22023';
 end if;
 perform 1 from public.school_classes c where c.school_id=p_school_id and c.id=any(p_class_ids)
  and (p_branch_id is null or c.branch_id=p_branch_id) order by c.id for update;
 get diagnostics linked_count=row_count;
 if linked_count<>cardinality(p_class_ids) then
  raise exception 'One or more classes no longer belong to the selected school or branch' using errcode='22023';
 end if;
 insert into public.school_subjects(school_id,name) values(p_school_id,btrim(p_name)) returning id into new_id;
 insert into public.school_class_subjects(school_id,class_id,subject_id)
 select p_school_id,id,new_id from unnest(p_class_ids) id;
 insert into schools_private.audit_log(school_id,actor_id,action,target_id)
 values(p_school_id,auth.uid(),'subject.created',new_id);
 return new_id;
end $$;
revoke all on function schools_private.create_subject_with_classes(uuid,text,uuid[],uuid) from public,anon,authenticated;
grant execute on function schools_private.create_subject_with_classes(uuid,text,uuid[],uuid) to authenticated;

create function public.schools_create_subject_with_classes(p_school_id uuid,p_name text,p_class_ids uuid[],p_branch_id uuid default null)
returns uuid language sql security invoker set search_path='' as $$
 select schools_private.create_subject_with_classes(p_school_id,p_name,p_class_ids,p_branch_id)
$$;
revoke all on function public.schools_create_subject_with_classes(uuid,text,uuid[],uuid) from public,anon,authenticated;
grant execute on function public.schools_create_subject_with_classes(uuid,text,uuid[],uuid) to authenticated;

commit;
