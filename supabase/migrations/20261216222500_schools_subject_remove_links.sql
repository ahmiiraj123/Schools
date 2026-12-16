begin;
create function schools_private.prune_subject_array(contents jsonb, subject_id uuid)
returns jsonb language sql immutable set search_path='' as $$
 select case when jsonb_typeof(contents)='array' then coalesce((
   select jsonb_agg(e.item order by e.ordinality) from jsonb_array_elements(contents) with ordinality as e(item,ordinality)
   where e.item->>'subject_id' is distinct from subject_id::text
 ),'[]'::jsonb) else contents end
$$;
revoke all on function schools_private.prune_subject_array(jsonb,uuid) from public,anon,authenticated;

create function schools_private.prune_subject_document(contents jsonb,subject_id uuid,keys text[])
returns jsonb language plpgsql immutable set search_path='' as $$
declare k text;
begin
 if jsonb_typeof(contents) is distinct from 'object' then return contents;end if;
 foreach k in array keys loop
  if jsonb_typeof(contents->k)='array' then
   contents:=jsonb_set(contents,array[k],schools_private.prune_subject_array(contents->k,subject_id),false);
  end if;
 end loop;
 return contents;
end $$;
revoke all on function schools_private.prune_subject_document(jsonb,uuid,text[]) from public,anon,authenticated;

create or replace function schools_private.mutate_catalogue_subject(p_school_id uuid,p_subject_id uuid,p_expected_name text,p_action text,p_name text default null)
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
  -- Timetable, classes and teacher links are configuration. Actual records are not.
  if exists(select from public.school_lessons l where l.school_id=p_school_id and l.subject_id=p_subject_id)
    or exists(select from public.school_assignments a where a.school_id=p_school_id and a.subject_id=p_subject_id)
    or exists(select from public.school_exams e where e.school_id=p_school_id and e.subject_id=p_subject_id) then
   raise exception 'This subject has published periods, assignments or exams. Their records cannot be deleted here.' using errcode='P0013';
  end if;

  update public.school_timetable_plans p
   set config=schools_private.prune_subject_document(p.config,p_subject_id,array['requirements','qualifications']),version=p.version+1
   where p.school_id=p_school_id and p.config is distinct from schools_private.prune_subject_document(p.config,p_subject_id,array['requirements','qualifications']);

  update public.school_timetable_drafts d
   set body=schools_private.prune_subject_document(d.body,p_subject_id,array['slots','pattern','missing','template_missing']),
       draft_id=gen_random_uuid(),revision=d.revision+1,updated_at=statement_timestamp()
   where d.school_id=p_school_id and d.body is distinct from schools_private.prune_subject_document(d.body,p_subject_id,array['slots','pattern','missing','template_missing']);

  with affected as materialized (
   select r.school_id,r.branch_id,schools_private.prune_subject_array(r.pattern,p_subject_id) pattern
   from public.school_rolling_timetables r where r.school_id=p_school_id
      and r.pattern is distinct from schools_private.prune_subject_array(r.pattern,p_subject_id)
  )
  update public.school_rolling_timetables r
  set pattern=a.pattern,active=r.active and jsonb_array_length(a.pattern)>0,
      last_note=case when r.active and jsonb_array_length(a.pattern)=0 then 'Stopped because no repeating subjects remain.' else r.last_note end
  from affected a where r.school_id=a.school_id and r.branch_id=a.branch_id;

  -- Class subject links cascade to teacher subject links; lesson history stays untouched.
  delete from public.school_subjects where school_id=p_school_id and id=p_subject_id;
 end if;
 insert into schools_private.audit_log(school_id,actor_id,action,target_id)
 values(p_school_id,auth.uid(),case when p_action='rename' then 'subject.renamed' else 'subject.deleted' end,p_subject_id);
 return true;
end $$;

commit;
