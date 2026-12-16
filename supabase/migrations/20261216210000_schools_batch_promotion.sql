begin;
lock table public.school_students in share row exclusive mode;
create table schools_private.student_class_history(
 school_id uuid not null, class_id uuid not null, student_id uuid not null,
 primary key(school_id,class_id,student_id),
 foreign key(school_id,student_id) references public.school_students(school_id,id) on delete cascade
);
alter table schools_private.student_class_history enable row level security;
revoke all on schools_private.student_class_history from public,anon,authenticated;
insert into schools_private.student_class_history select school_id,class_id,id from public.school_students;
create function schools_private.track_student_class() returns trigger language plpgsql security definer set search_path='' as $$
begin
 insert into schools_private.student_class_history values(new.school_id,new.class_id,new.id) on conflict do nothing;
 return new;
end $$;
revoke all on function schools_private.track_student_class() from public,anon,authenticated;
create trigger track_student_class after insert or update of class_id on public.school_students
for each row execute function schools_private.track_student_class();

alter table public.school_exam_results
 drop constraint school_exam_results_school_id_class_id_student_id_fkey,
 add constraint result_student_class_history foreign key(school_id,class_id,student_id) references schools_private.student_class_history;
alter table public.school_assignment_submissions
 drop constraint school_assignment_submissions_school_id_class_id_student_i_fkey,
 add constraint submission_student_class_history foreign key(school_id,class_id,student_id) references schools_private.student_class_history;

-- A pupil and their guardian retain only their own published work, not other
-- pupils' results or uncompleted assignments in a previous class.
create function schools_private.owns_historical_academic_record(t uuid, record_id uuid, exam boolean)
returns boolean language sql stable security definer set search_path='' as $$
 select exists(
  select from public.school_students s
  where s.school_id=t
   and ((s.user_id=(select auth.uid()) and schools_private.has_role(t,array['student']::public.school_role[]))
    or (schools_private.has_role(t,array['parent']::public.school_role[]) and exists(
        select from schools_private.guardians g where g.school_id=t and g.student_id=s.id and g.guardian_user_id=(select auth.uid()))))
   and case when exam then exists(select from public.school_exam_results r where r.school_id=t and r.exam_id=record_id and r.student_id=s.id)
       else exists(select from public.school_assignment_submissions r where r.school_id=t and r.assignment_id=record_id and r.student_id=s.id) end
 )
$$;
revoke all on function schools_private.owns_historical_academic_record(uuid,uuid,boolean) from public,anon;
grant execute on function schools_private.owns_historical_academic_record(uuid,uuid,boolean) to authenticated;
create policy historical_own_exam on public.school_exams for select to authenticated using (
 published and schools_private.owns_historical_academic_record(school_id,id,true));
create policy historical_own_assignment on public.school_assignments for select to authenticated using (
 published and schools_private.owns_historical_academic_record(school_id,id,false));

create function schools_private.promote_class_batch(p_school_id uuid,p_source uuid,p_target uuid,p_students uuid[],p_expected uuid[])
returns jsonb language plpgsql security definer set search_path='' as $$
declare source_branch uuid; ids uuid[]; moved int; school_day date;
begin
 if not coalesce(schools_private.has_role(p_school_id,array['owner','administrator']::public.school_role[]),false) then
  raise exception 'School owner or administrator required.' using errcode='42501';
 end if;
 if p_target is not null then
  perform pg_advisory_xact_lock(hashtextextended(p_school_id::text,8611));
  perform 1 from public.school_classes where school_id=p_school_id and id in (p_source,p_target) order by id for update;
 end if;
 select branch_id into source_branch from public.school_classes where school_id=p_school_id and id=p_source;
 if not found then raise exception 'Source class is unavailable.' using errcode='22023';end if;
 if p_target is null then
  if (select count(*) from public.school_students where school_id=p_school_id and class_id=p_source)>500 then
   raise exception 'A class with over 500 students cannot be promoted in this view.' using errcode='P0014';
  end if;
  return jsonb_build_object('students',coalesce((select jsonb_agg(jsonb_build_object('id',s.id,'name',s.display_name,'number',s.student_number) order by s.display_name,s.id)
    from public.school_students s where s.school_id=p_school_id and s.class_id=p_source),'[]'::jsonb),
   'targets',coalesce((select jsonb_agg(jsonb_build_object('id',c.id,'name',c.name,'year',c.academic_year) order by c.name,c.academic_year,c.id)
    from public.school_classes c where c.school_id=p_school_id and c.branch_id=source_branch and c.id<>p_source),'[]'::jsonb));
 end if;
 if p_target=p_source or not exists(select from public.school_classes where school_id=p_school_id and id=p_target and branch_id=source_branch)
  or cardinality(p_students) is null or cardinality(p_students) not between 1 and 500 or cardinality(p_expected) not between 1 and 500
  or cardinality(p_students)<>(select count(distinct x) from unnest(p_students) x) then
  raise exception 'Choose a different class in the same branch and select students.' using errcode='22023';
 end if;
 perform 1 from public.school_students where school_id=p_school_id and class_id=p_source order by id for update;
 select array_agg(id order by id) into ids from public.school_students where school_id=p_school_id and class_id=p_source;
 if ids is distinct from (select array_agg(x order by x) from unnest(p_expected) x) or not coalesce(p_students <@ ids,false) then
  raise exception 'This class roster changed. Reopen Promote batch and review it again.' using errcode='40001';
 end if;
 -- Never replace an existing decision with a different result.
 if exists(select from public.school_student_progression r where r.school_id=p_school_id and r.from_class_id=p_source and r.student_id=any(p_students)
  and (r.decision<>'promote' or r.to_class_id is distinct from p_target)) then
  raise exception 'A selected student already has a different progression decision. No students were moved.' using errcode='P0014';
 end if;
 school_day:=(statement_timestamp() at time zone schools_private.planning_zone(p_school_id))::date;
 insert into public.school_student_progression(school_id,student_id,from_class_id,to_class_id,decision,effective_day)
 select p_school_id,x,p_source,p_target,'promote',school_day from unnest(p_students) x
 on conflict(school_id,student_id,from_class_id) do nothing;
 if (select count(*) from public.school_student_progression where school_id=p_school_id and from_class_id=p_source and student_id=any(p_students) and decision='promote' and to_class_id=p_target)<>cardinality(p_students) then
  raise exception 'A progression decision changed. No students were moved.' using errcode='40001';
 end if;
 update public.school_students set class_id=p_target where school_id=p_school_id and class_id=p_source and id=any(p_students);
 get diagnostics moved=row_count;
 if moved<>cardinality(p_students) then raise exception 'The roster changed. Nothing was moved.' using errcode='40001';end if;
 insert into schools_private.audit_log(school_id,actor_id,action,target_id) values(p_school_id,auth.uid(),'class.batch_promoted',p_source);
 return jsonb_build_object('moved',moved,'effective_day',school_day);
end $$;
revoke all on function schools_private.promote_class_batch(uuid,uuid,uuid,uuid[],uuid[]) from public,anon;
grant execute on function schools_private.promote_class_batch(uuid,uuid,uuid,uuid[],uuid[]) to authenticated;
create function public.schools_promote_class_batch(p_school_id uuid,p_source uuid,p_target uuid default null,p_students uuid[] default null,p_expected uuid[] default null)
returns jsonb language sql security invoker set search_path='' as $$
select schools_private.promote_class_batch(p_school_id,p_source,p_target,p_students,p_expected)
$$;
revoke all on function public.schools_promote_class_batch(uuid,uuid,uuid,uuid[],uuid[]) from public,anon;
grant execute on function public.schools_promote_class_batch(uuid,uuid,uuid,uuid[],uuid[]) to authenticated;
commit;
