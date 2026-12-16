begin;
create table public.school_teacher_subjects (
 school_id uuid not null,
 class_id uuid not null,
 teacher_user_id uuid not null,
 subject_id uuid not null,
 primary key(school_id,class_id,teacher_user_id,subject_id),
 foreign key(school_id,class_id,teacher_user_id) references schools_private.teacher_classes(school_id,class_id,teacher_user_id) on delete cascade,
 foreign key(school_id,class_id,subject_id) references public.school_class_subjects(school_id,class_id,subject_id) on delete cascade
);
create index school_teacher_subjects_subject_idx on public.school_teacher_subjects(school_id,class_id,subject_id);
alter table public.school_teacher_subjects enable row level security;
revoke all on public.school_teacher_subjects from public,anon,authenticated;
grant select on public.school_teacher_subjects to authenticated;
create policy school_teacher_subject_read on public.school_teacher_subjects for select to authenticated
 using (schools_private.has_role(school_id,array['owner','principal','vice_principal','administrator']::public.school_role[]));

insert into public.school_teacher_subjects(school_id,class_id,teacher_user_id,subject_id)
 select distinct l.school_id,l.class_id,l.teacher_user_id,l.subject_id
 from public.school_lessons l
 join public.school_class_subjects c using(school_id,class_id,subject_id)
 join schools_private.teacher_classes t using(school_id,class_id,teacher_user_id);

create function schools_private.set_class_teacher_subject(p_school_id uuid,p_class_id uuid,p_user_id uuid,p_subject_id uuid,p_active boolean)
returns boolean language plpgsql security definer set search_path to '' as $$
begin
 if not coalesce(schools_private.has_role(p_school_id,array['owner','principal','vice_principal','administrator']::public.school_role[]),false) then
  raise exception 'Class management access required' using errcode='42501';
 end if;
 perform schools_private.require_link_actor(p_school_id,p_user_id,'teacher',p_active);
 perform 1 from public.school_classes where school_id=p_school_id and id=p_class_id for update;
 if not found then raise exception 'Class not available' using errcode='22023'; end if;
 if p_subject_id is null or not exists(select 1 from public.school_class_subjects where school_id=p_school_id and class_id=p_class_id and subject_id=p_subject_id) then
  raise exception 'Select a subject assigned to this class' using errcode='22023';
 end if;
 if p_active then
  insert into schools_private.teacher_classes(school_id,class_id,teacher_user_id) values(p_school_id,p_class_id,p_user_id) on conflict do nothing;
  insert into public.school_teacher_subjects(school_id,class_id,teacher_user_id,subject_id)
   values(p_school_id,p_class_id,p_user_id,p_subject_id) on conflict do nothing;
 else
  delete from public.school_teacher_subjects where school_id=p_school_id and class_id=p_class_id and teacher_user_id=p_user_id and subject_id=p_subject_id;
 end if;
 if found then
  insert into schools_private.audit_log(school_id,actor_id,action,target_id,subject_user_id)
  values(p_school_id,auth.uid(),'teacher_subject.'||case when p_active then 'link' else 'unlink' end,p_class_id,p_user_id);
 end if;
 return true;
end $$;
revoke all on function schools_private.set_class_teacher_subject(uuid,uuid,uuid,uuid,boolean) from public,anon;
grant execute on function schools_private.set_class_teacher_subject(uuid,uuid,uuid,uuid,boolean) to authenticated;
create function public.schools_set_class_teacher_subject(p_school_id uuid,p_class_id uuid,p_user_id uuid,p_subject_id uuid,p_active boolean)
returns boolean language sql security invoker set search_path to '' as $$
 select schools_private.set_class_teacher_subject(p_school_id,p_class_id,p_user_id,p_subject_id,p_active)
$$;
revoke all on function public.schools_set_class_teacher_subject(uuid,uuid,uuid,uuid,boolean) from public,anon;
grant execute on function public.schools_set_class_teacher_subject(uuid,uuid,uuid,uuid,boolean) to authenticated;
commit;
