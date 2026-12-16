begin;
create table public.school_class_subjects (
 school_id uuid not null,
 class_id uuid not null,
 subject_id uuid not null,
 primary key (school_id,class_id,subject_id),
 foreign key (school_id,class_id) references public.school_classes(school_id,id) on delete cascade,
 foreign key (school_id,subject_id) references public.school_subjects(school_id,id) on delete cascade
);
create index school_class_subjects_subject_idx on public.school_class_subjects(school_id,subject_id);
alter table public.school_class_subjects enable row level security;
revoke all on public.school_class_subjects from anon,authenticated;
grant select on public.school_class_subjects to authenticated;
create policy class_subjects_read on public.school_class_subjects for select to authenticated
 using (schools_private.catalog_read(school_id,class_id,null));

insert into public.school_class_subjects(school_id,class_id,subject_id)
select school_id,class_id,subject_id from public.school_lessons where subject_id is not null
union select school_id,class_id,subject_id from public.school_assignments where subject_id is not null
union select school_id,class_id,subject_id from public.school_exams where subject_id is not null;

create function schools_private.configure_class_subjects(p_school_id uuid,p_class_id uuid,p_expected uuid[],p_subject_ids uuid[])
returns uuid[] language plpgsql security definer set search_path to '' as $$
declare current_set uuid[]; desired_set uuid[]; expected_set uuid[];
begin
 if not coalesce(schools_private.has_role(p_school_id,array['owner','principal','vice_principal','administrator']::public.school_role[]),false) then
  raise exception 'Class management access required' using errcode='42501';
 end if;
 if p_expected is null or p_subject_ids is null or cardinality(p_expected)>1000 or cardinality(p_subject_ids)>1000
    or array_position(p_expected,null::uuid) is not null or array_position(p_subject_ids,null::uuid) is not null then
  raise exception 'Invalid subject selection' using errcode='22023';
 end if;
 perform 1 from public.school_classes where school_id=p_school_id and id=p_class_id for update;
 if not found then raise exception 'Class not found in this school' using errcode='22023'; end if;
 select coalesce(array_agg(subject_id order by subject_id),'{}') into current_set from public.school_class_subjects where school_id=p_school_id and class_id=p_class_id;
 select coalesce(array_agg(distinct val order by val),'{}') into expected_set from unnest(p_expected) u(val);
 if current_set is distinct from expected_set then raise exception 'Class subjects changed; reload before saving' using errcode='40001'; end if;
 select coalesce(array_agg(distinct val order by val),'{}') into desired_set from unnest(p_subject_ids) u(val);
 if exists(select from unnest(desired_set) u(id) where not exists(select from public.school_subjects s where s.school_id=p_school_id and s.id=u.id)) then
  raise exception 'Select subjects from this school' using errcode='22023';
 end if;
 delete from public.school_class_subjects where school_id=p_school_id and class_id=p_class_id and not(subject_id=any(desired_set));
 insert into public.school_class_subjects(school_id,class_id,subject_id)
 select p_school_id,p_class_id,subject from unnest(desired_set) subject on conflict do nothing;
 return desired_set;
end $$;
revoke all on function schools_private.configure_class_subjects(uuid,uuid,uuid[],uuid[]) from public,anon;
grant execute on function schools_private.configure_class_subjects(uuid,uuid,uuid[],uuid[]) to authenticated;

create function public.schools_set_class_subjects(p_school_id uuid,p_class_id uuid,p_expected uuid[],p_subject_ids uuid[])
returns uuid[] language sql security invoker set search_path to '' as $$
 select schools_private.configure_class_subjects(p_school_id,p_class_id,p_expected,p_subject_ids)
$$;
revoke all on function public.schools_set_class_subjects(uuid,uuid,uuid[],uuid[]) from public,anon;
grant execute on function public.schools_set_class_subjects(uuid,uuid,uuid[],uuid[]) to authenticated;
commit;
