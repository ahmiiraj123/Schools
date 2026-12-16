begin;
-- Keep older shared links until a manager explicitly decides which teacher stays.
alter table public.school_teacher_subjects add column legacy_shared boolean not null default false;
update public.school_teacher_subjects t set legacy_shared=true
from (select school_id,class_id,subject_id from public.school_teacher_subjects group by 1,2,3 having count(*)>1) old
where t.school_id=old.school_id and t.class_id=old.class_id and t.subject_id=old.subject_id;
create unique index schools_one_teacher_per_subject on public.school_teacher_subjects(school_id,class_id,subject_id) where not legacy_shared;

create function schools_private.enforce_one_teacher_per_subject()
returns trigger language plpgsql security definer set search_path to '' as $$
declare subject_name text;
begin
 if tg_op='UPDATE' then
  if (new.school_id,new.class_id,new.subject_id,new.teacher_user_id) is not distinct from (old.school_id,old.class_id,old.subject_id,old.teacher_user_id) then
   new.legacy_shared:=old.legacy_shared;
   return new;
  end if;
 end if;
 new.legacy_shared:=false;
 if tg_op='INSERT' and exists(select from public.school_teacher_subjects t
  where t.school_id=new.school_id and t.class_id=new.class_id and t.subject_id=new.subject_id and t.teacher_user_id=new.teacher_user_id) then
  return new; -- An existing link can be saved again without changing it.
 end if;
 if exists(select from public.school_teacher_subjects t
  where t.school_id=new.school_id and t.class_id=new.class_id and t.subject_id=new.subject_id and t.teacher_user_id<>new.teacher_user_id) then
  select s.name into subject_name from public.school_subjects s where s.school_id=new.school_id and s.id=new.subject_id;
  raise exception '% already has a teacher in this class. Remove the old subject link first.',coalesce(subject_name,'This subject') using errcode='P0015';
 end if;
 return new;
end $$;
revoke all on function schools_private.enforce_one_teacher_per_subject() from public,anon,authenticated;
create trigger enforce_one_teacher_per_subject before insert or update on public.school_teacher_subjects
 for each row execute function schools_private.enforce_one_teacher_per_subject();

create or replace function schools_private.set_class_teacher_subject(p_school_id uuid,p_class_id uuid,p_user_id uuid,p_subject_id uuid,p_active boolean)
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
   values(p_school_id,p_class_id,p_user_id,p_subject_id) on conflict (school_id,class_id,teacher_user_id,subject_id) do nothing;
 else
  delete from public.school_teacher_subjects where school_id=p_school_id and class_id=p_class_id and teacher_user_id=p_user_id and subject_id=p_subject_id;
 end if;
 if found then
  insert into schools_private.audit_log(school_id,actor_id,action,target_id,subject_user_id)
  values(p_school_id,auth.uid(),'teacher_subject.'||case when p_active then 'link' else 'unlink' end,p_class_id,p_user_id);
 end if;
 return true;
end $$;

create or replace function schools_private.teachers_workspace(p_school_id uuid,p_branch_id uuid,p_teacher_id uuid,p_class_id uuid,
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
    select p_school_id,p_class_id,p_teacher_id,id from unnest(desired) id on conflict (school_id,class_id,teacher_user_id,subject_id) do nothing;
  insert into schools_private.audit_log(school_id,actor_id,action,target_id,subject_user_id) values(p_school_id,auth.uid(),'teacher_class.links_saved',p_class_id,p_teacher_id);
 end if;
 return jsonb_build_object('linked',true,'selected',desired);
end $$;

create or replace function schools_private.guard_lesson_teacher()
returns trigger language plpgsql security definer set search_path to '' as $$
begin
 select c.branch_id into new.branch_id from public.school_classes c where c.school_id=new.school_id and c.id=new.class_id;
 if not found then raise exception 'Choose a class in this school' using errcode='22023'; end if;
 new.room:=lower(btrim(new.room));
 -- A branch move cascades through the FK without changing an already scheduled teacher.
 if tg_op='UPDATE' and (new.school_id,new.class_id,new.subject_id,new.teacher_user_id,new.begins_at,new.ends_at,new.room)
  is not distinct from (old.school_id,old.class_id,old.subject_id,old.teacher_user_id,old.begins_at,old.ends_at,old.room) then
  return new;
 end if;
 perform 1 from public.school_memberships m where m.school_id=new.school_id and m.user_id=new.teacher_user_id and m.role='teacher' and m.active for share;
 if not found then raise exception 'Choose an active teacher from this school' using errcode='42501'; end if;
 -- No persisted links if the period later fails any integrity or overlap check.
 insert into public.school_class_subjects(school_id,class_id,subject_id) values(new.school_id,new.class_id,new.subject_id) on conflict do nothing;
 insert into schools_private.teacher_classes(school_id,class_id,teacher_user_id) values(new.school_id,new.class_id,new.teacher_user_id) on conflict do nothing;
 insert into public.school_teacher_subjects(school_id,class_id,teacher_user_id,subject_id)
 values(new.school_id,new.class_id,new.teacher_user_id,new.subject_id) on conflict (school_id,class_id,teacher_user_id,subject_id) do nothing;
 return new;
end $$;

commit;
