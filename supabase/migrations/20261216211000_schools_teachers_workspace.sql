begin;
create function schools_private.teachers_workspace(p_school_id uuid,p_branch_id uuid,p_teacher_id uuid,p_class_id uuid,
 p_subject_ids uuid[],p_expected_subjects uuid[],p_expected_linked boolean)
returns jsonb language plpgsql security definer set search_path to '' as $$
declare current_subjects uuid[]; desired uuid[]; assigned boolean; membership_active boolean;
begin
 if not coalesce(schools_private.has_role(p_school_id,array['owner','principal','vice_principal','administrator']::public.school_role[]),false) then
  raise exception 'Class management access required' using errcode='42501';
 end if;
 if p_branch_id is not null and not exists(select from public.school_branches b where b.school_id=p_school_id and b.id=p_branch_id) then
  raise exception 'Branch not available' using errcode='22023';
 end if;
 if p_teacher_id is null and p_class_id is null and p_subject_ids is null then
  return jsonb_build_object('teachers',coalesce((
   select jsonb_agg(to_jsonb(t) order by t.active desc,lower(t.name),t.id) from (
    select m.user_id id,coalesce(nullif(btrim(d.display_name),''),'Teacher · '||right(m.user_id::text,6)) name,m.active
    from public.school_memberships m left join public.school_staff_directory d on d.school_id=m.school_id and d.user_id=m.user_id
    where m.school_id=p_school_id and m.role='teacher'
   )t),'[]'::jsonb));
 end if;
 select m.active into membership_active from public.school_memberships m where m.school_id=p_school_id and m.user_id=p_teacher_id and m.role='teacher';
 if not found then raise exception 'Teacher is not available in this school' using errcode='42501';end if;
 if p_class_id is null and p_subject_ids is null then
  return jsonb_build_object('classes',coalesce((
   select jsonb_agg(to_jsonb(c) order by lower(c.branch),lower(c.name),c."year" desc,c.id) from (
    select c.id,c.name,c.academic_year as "year",b.name branch,(tc.teacher_user_id is not null) linked
    from public.school_classes c join public.school_branches b on b.school_id=c.school_id and b.id=c.branch_id
    left join schools_private.teacher_classes tc on tc.school_id=c.school_id and tc.class_id=c.id and tc.teacher_user_id=p_teacher_id
    where c.school_id=p_school_id and (p_branch_id is null or c.branch_id=p_branch_id)
   )c),'[]'::jsonb),'active',membership_active);
 end if;
 if p_subject_ids is not null then
  perform schools_private.require_link_actor(p_school_id,p_teacher_id,'teacher',true);
  perform 1 from public.school_classes c where c.school_id=p_school_id and c.id=p_class_id and (p_branch_id is null or c.branch_id=p_branch_id) for update;
  if not found then raise exception 'Class not available in this branch' using errcode='22023';end if;
 elsif not exists(select from public.school_classes c where c.school_id=p_school_id and c.id=p_class_id and (p_branch_id is null or c.branch_id=p_branch_id)) then
  raise exception 'Class not available in this branch' using errcode='22023';
 end if;
 select exists(select from schools_private.teacher_classes tc where tc.school_id=p_school_id and tc.class_id=p_class_id and tc.teacher_user_id=p_teacher_id) into assigned;
 select coalesce(array_agg(t.subject_id order by t.subject_id),'{}'::uuid[]) into current_subjects
 from public.school_teacher_subjects t where t.school_id=p_school_id and t.class_id=p_class_id and t.teacher_user_id=p_teacher_id;
 if p_subject_ids is null then
  return jsonb_build_object('linked',assigned,'selected',current_subjects,'subjects',coalesce((
   select jsonb_agg(jsonb_build_object('id',s.id,'name',s.name) order by lower(s.name),s.id)
   from public.school_class_subjects j join public.school_subjects s on s.school_id=j.school_id and s.id=j.subject_id
   where j.school_id=p_school_id and j.class_id=p_class_id),'[]'::jsonb));
 end if;
 if cardinality(p_subject_ids)>500 or p_expected_subjects is null or cardinality(p_expected_subjects)>500
 or cardinality(p_subject_ids)<>(select count(distinct id) from unnest(p_subject_ids) id) then
  raise exception 'Invalid subject selection' using errcode='22023';
 end if;
 if assigned is distinct from p_expected_linked or current_subjects is distinct from array(select x from unnest(p_expected_subjects) x order by x) then
  raise exception 'These links changed. Reopen the class before saving.' using errcode='40001';
 end if;
 if exists(select from unnest(p_subject_ids) id where not exists(
  select from public.school_class_subjects j where j.school_id=p_school_id and j.class_id=p_class_id and j.subject_id=id)) then
  raise exception 'Choose only subjects from this class' using errcode='22023';
 end if;
 desired:=array(select x from unnest(p_subject_ids) x order by x);
 if not assigned or desired is distinct from current_subjects then
  insert into schools_private.teacher_classes(school_id,class_id,teacher_user_id) values(p_school_id,p_class_id,p_teacher_id) on conflict do nothing;
  delete from public.school_teacher_subjects t where t.school_id=p_school_id and t.class_id=p_class_id and t.teacher_user_id=p_teacher_id and not(t.subject_id=any(desired));
  insert into public.school_teacher_subjects(school_id,class_id,teacher_user_id,subject_id)
    select p_school_id,p_class_id,p_teacher_id,id from unnest(desired) id on conflict do nothing;
  insert into schools_private.audit_log(school_id,actor_id,action,target_id,subject_user_id) values(p_school_id,auth.uid(),'teacher_class.links_saved',p_class_id,p_teacher_id);
 end if;
 return jsonb_build_object('linked',true,'selected',desired);
end $$;
revoke all on function schools_private.teachers_workspace(uuid,uuid,uuid,uuid,uuid[],uuid[],boolean) from public,anon;
grant execute on function schools_private.teachers_workspace(uuid,uuid,uuid,uuid,uuid[],uuid[],boolean) to authenticated;
create function public.schools_teachers_workspace(p_school_id uuid,p_branch_id uuid default null,p_teacher_id uuid default null,p_class_id uuid default null,
 p_subject_ids uuid[] default null,p_expected_subjects uuid[] default null,p_expected_linked boolean default null)
returns jsonb language sql security invoker set search_path to '' as $$
 select schools_private.teachers_workspace(p_school_id,p_branch_id,p_teacher_id,p_class_id,p_subject_ids,p_expected_subjects,p_expected_linked)
$$;
revoke all on function public.schools_teachers_workspace(uuid,uuid,uuid,uuid,uuid[],uuid[],boolean) from public,anon;
grant execute on function public.schools_teachers_workspace(uuid,uuid,uuid,uuid,uuid[],uuid[],boolean) to authenticated;
commit;
