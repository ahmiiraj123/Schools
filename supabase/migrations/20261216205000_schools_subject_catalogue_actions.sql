begin;

create function schools_private.mutate_catalogue_subject(p_school_id uuid,p_subject_id uuid,p_expected_name text,p_action text,p_name text default null)
returns boolean language plpgsql security definer set search_path to '' as $$
declare existing text; new_name text:=btrim(p_name);
begin
 if not coalesce(schools_private.academic_lead(p_school_id),false) or (p_action='delete' and not coalesce(schools_private.has_role(p_school_id,array['owner','administrator','principal','vice_principal']::public.school_role[]),false)) then
  raise exception 'Subject management unavailable' using errcode='42501';
 end if;
 if p_action is null or p_action not in ('rename','delete') then raise exception 'Invalid subject action' using errcode='22023';end if;
 perform pg_advisory_xact_lock(hashtextextended(p_school_id::text,8141));
 select s.name into existing from public.school_subjects s where s.school_id=p_school_id and s.id=p_subject_id for update;
 if not found or existing is distinct from p_expected_name then
  raise exception 'This subject changed. Refresh Subjects before trying again.' using errcode='40001';
 end if;
 if p_action='rename' then
  if new_name is null or length(new_name) not between 1 and 100 then raise exception 'Enter a subject name' using errcode='22023';end if;
  if existing=new_name then return true;end if;
  update public.school_subjects set name=new_name where school_id=p_school_id and id=p_subject_id;
 else
  if exists(select from public.school_class_subjects c where c.school_id=p_school_id and c.subject_id=p_subject_id)
    or exists(select from public.school_lessons l where l.school_id=p_school_id and l.subject_id=p_subject_id)
    or exists(select from public.school_assignments a where a.school_id=p_school_id and a.subject_id=p_subject_id)
    or exists(select from public.school_exams e where e.school_id=p_school_id and e.subject_id=p_subject_id)
    or exists(select from public.school_timetable_plans p where p.school_id=p_school_id and jsonb_path_exists(p.config,'$.**.subject_id ? (@ == $id)',jsonb_build_object('id',p_subject_id)))
    or exists(select from public.school_timetable_drafts d where d.school_id=p_school_id and jsonb_path_exists(d.body,'$.**.subject_id ? (@ == $id)',jsonb_build_object('id',p_subject_id)))
    or exists(select from public.school_rolling_timetables r where r.school_id=p_school_id and r.active and jsonb_path_exists(r.pattern,'$.**.subject_id ? (@ == $id)',jsonb_build_object('id',p_subject_id))) then
     raise exception 'This subject is linked to a class, timetable, assignment or exam. No records were deleted.' using errcode='P0013';
  end if;
  delete from public.school_subjects where school_id=p_school_id and id=p_subject_id;
 end if;
 insert into schools_private.audit_log(school_id,actor_id,action,target_id)
 values(p_school_id,auth.uid(),case when p_action='rename' then 'subject.renamed' else 'subject.deleted' end,p_subject_id);
 return true;
end $$;
revoke all on function schools_private.mutate_catalogue_subject(uuid,uuid,text,text,text) from public,anon;
grant execute on function schools_private.mutate_catalogue_subject(uuid,uuid,text,text,text) to authenticated;
create function public.schools_manage_subject(p_school_id uuid,p_subject_id uuid,p_expected_name text,p_action text,p_name text default null)
returns boolean language sql security invoker set search_path to '' as $$
 select schools_private.mutate_catalogue_subject(p_school_id,p_subject_id,p_expected_name,p_action,p_name)
$$;
revoke all on function public.schools_manage_subject(uuid,uuid,text,text,text) from public,anon;
grant execute on function public.schools_manage_subject(uuid,uuid,text,text,text) to authenticated;

commit;
