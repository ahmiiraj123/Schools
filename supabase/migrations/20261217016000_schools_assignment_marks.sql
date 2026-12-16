begin;
alter table public.school_assignments
 add column assignment_total_marks numeric,
 add column assignment_pass_marks numeric,
 add constraint valid_assignment_mark_scheme check(
  (assignment_total_marks is null and assignment_pass_marks is null) or
  (submission_type in ('physical','online') and assignment_total_marks is not null and assignment_pass_marks is not null
   and assignment_total_marks between 0.01 and 10000 and assignment_pass_marks between 0.01 and assignment_total_marks
   and round(assignment_total_marks,2)=assignment_total_marks and round(assignment_pass_marks,2)=assignment_pass_marks));

create table schools_private.assignment_marks(
 school_id uuid not null,assignment_id uuid not null,student_id uuid not null,
 score numeric not null check(score between 0 and 10000 and round(score,2)=score), graded_by uuid, graded_at timestamptz not null default statement_timestamp(),
 primary key(school_id,assignment_id,student_id),
 foreign key(school_id,assignment_id) references public.school_assignments(school_id,id),
 foreign key(school_id,student_id) references public.school_students(school_id,id)
);
alter table schools_private.assignment_marks enable row level security;
revoke all on schools_private.assignment_marks from public,anon,authenticated,service_role;

create function schools_private.guard_assignment_mark_scheme() returns trigger
language plpgsql set search_path='' as $$
begin
 if old.assignment_total_marks is not null and
  (old.assignment_total_marks,old.assignment_pass_marks,old.class_id,old.subject_id,old.submission_type)
   is distinct from (new.assignment_total_marks,new.assignment_pass_marks,new.class_id,new.subject_id,new.submission_type) then
  raise exception 'The grading scheme and roster cannot be changed after assignment setup.' using errcode='55000';end if;
 return new;
end $$;
revoke all on function schools_private.guard_assignment_mark_scheme() from public,anon,authenticated,service_role;
create trigger assignment_mark_scheme_guard before update on public.school_assignments for each row
 execute function schools_private.guard_assignment_mark_scheme();

create function schools_private.can_grade_assignment(t uuid,c uuid,s uuid) returns boolean
language sql stable security definer set search_path='' as $$
 select coalesce(schools_private.assignment_teacher(t,c,s),false)
  and not exists(select from schools_private.teacher_panel_preferences p where p.school_id=t
   and p.teacher_user_id=(select auth.uid()) and not ('learning'=any(p.panels)))
$$;
revoke all on function schools_private.can_grade_assignment(uuid,uuid,uuid) from public,anon,authenticated,service_role;

create function public.schools_post_marked_assignment(p_school_id uuid,p_class_id uuid,p_subject_id uuid,p_title text,p_instructions text,
 p_due_at timestamptz,p_schedule_at timestamptz,p_submission_type text,p_total_marks numeric,p_pass_marks numeric)
returns jsonb language plpgsql security definer set search_path='' as $$
declare result jsonb;
begin
 if not (coalesce(schools_private.academic_lead(p_school_id),false) or schools_private.can_grade_assignment(p_school_id,p_class_id,p_subject_id)) then
  raise exception 'Choose a class and subject you are assigned to' using errcode='42501';end if;
 if p_submission_type is null or p_submission_type not in ('physical','online') or p_total_marks is null or p_pass_marks is null
  or p_total_marks not between 0.01 and 10000 or p_pass_marks not between 0.01 and p_total_marks
  or round(p_total_marks,2)<>p_total_marks or round(p_pass_marks,2)<>p_pass_marks then
  raise exception 'Enter total marks and passing marks, with passing marks no greater than the total' using errcode='22023';end if;
 result:=schools_private.post_assignment_mode(p_school_id,p_class_id,p_subject_id,p_title,p_instructions,p_due_at,p_schedule_at,null,p_submission_type,null);
 update public.school_assignments set assignment_total_marks=p_total_marks,assignment_pass_marks=p_pass_marks
  where school_id=p_school_id and id=(result->>'id')::uuid;
 return result||jsonb_build_object('total_marks',p_total_marks,'pass_marks',p_pass_marks);
end $$;

create function public.schools_assignment_gradebook(p_school_id uuid,p_assignment_id uuid,p_offset integer default 0,p_limit integer default 51)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare a public.school_assignments%rowtype; teacher boolean; manager boolean; pupil boolean; parent_role boolean; result jsonb;
begin
 if auth.uid() is null then raise exception 'Assignment grades are not available' using errcode='42501';end if;
 if p_limit is null or p_limit not between 1 and 100 or p_offset is null or p_offset not between 0 and 1000000 then
  raise exception 'Invalid assignment roster page' using errcode='22023';end if;
 select * into a from public.school_assignments x where x.school_id=p_school_id and x.id=p_assignment_id
  and x.published and x.submission_type in ('physical','online') and x.assignment_total_marks is not null;
 if not found then raise exception 'Assignment grades are not available' using errcode='42501';end if;
 teacher:=schools_private.can_grade_assignment(p_school_id,a.class_id,a.subject_id);
 manager:=coalesce(schools_private.academic_lead(p_school_id),false);
 pupil:=coalesce(schools_private.has_role(p_school_id,array['student']::public.school_role[]),false);
 parent_role:=coalesce(schools_private.has_role(p_school_id,array['parent']::public.school_role[]),false);
 if not (teacher or manager or exists(select from public.school_students p where p.school_id=p_school_id
   and (p.class_id=a.class_id or exists(select from schools_private.assignment_marks g where g.school_id=p_school_id and g.assignment_id=a.id and g.student_id=p.id))
   and ((pupil and p.user_id=auth.uid()) or (parent_role and exists(select from schools_private.guardians h
    where h.school_id=p_school_id and h.student_id=p.id and h.guardian_user_id=auth.uid()))))) then
  raise exception 'Assignment grades are not available' using errcode='42501';end if;
 select coalesce(jsonb_agg(to_jsonb(r) order by r.student_name,r.student_id),'[]') into result
 from (
  select s.id student_id,s.display_name student_name,g.score,(teacher and s.class_id=a.class_id) editable,
   case when g.score is null then 'ungraded' when g.score>=a.assignment_pass_marks then 'pass' else 'fail' end status
  from public.school_students s
  left join schools_private.assignment_marks g on g.school_id=s.school_id and g.assignment_id=a.id and g.student_id=s.id
  where s.school_id=p_school_id and (g.student_id is not null or s.class_id=a.class_id)
   and (teacher or manager or (pupil and s.user_id=auth.uid()) or (parent_role and exists(select from schools_private.guardians h
    where h.school_id=p_school_id and h.student_id=s.id and h.guardian_user_id=auth.uid())))
   and (g.student_id is not null or a.submission_type='physical' or exists(select from public.school_assignment_submissions r
    where r.school_id=s.school_id and r.assignment_id=a.id and r.student_id=s.id))
   and (teacher or manager or g.student_id is not null)
  order by s.display_name,s.id limit p_limit offset p_offset
 ) r;
 return jsonb_build_object('total',a.assignment_total_marks,'passing',a.assignment_pass_marks,'can_grade',teacher,'rows',result);
end $$;

create function public.schools_save_assignment_grade(p_school_id uuid,p_assignment_id uuid,p_student_id uuid,p_score numeric)
returns jsonb language plpgsql security definer set search_path='' as $$
declare a public.school_assignments%rowtype; expected numeric; returned numeric;
begin
 select * into a from public.school_assignments x where x.school_id=p_school_id and x.id=p_assignment_id
  and x.published and x.submission_type in ('physical','online') and x.assignment_total_marks is not null for update;
 if not found or not schools_private.can_grade_assignment(p_school_id,a.class_id,a.subject_id) then
  raise exception 'Only the assigned subject teacher can grade this assignment' using errcode='42501';end if;
 perform 1 from public.school_teacher_subjects j where j.school_id=p_school_id and j.class_id=a.class_id
  and j.subject_id=a.subject_id and j.teacher_user_id=auth.uid() for key share;
 if not found then raise exception 'Only the assigned subject teacher can grade this assignment' using errcode='42501';end if;
 if p_score is null or p_score not between 0 and a.assignment_total_marks or round(p_score,2)<>p_score then
  raise exception 'Enter a score between zero and the assignment total' using errcode='22023';end if;
 perform 1 from public.school_students p where p.school_id=p_school_id and p.id=p_student_id and p.class_id=a.class_id for share;
 if not found then raise exception 'The student is not enrolled in this class' using errcode='42501';end if;
 if a.submission_type='online' and not exists(select from public.school_assignment_submissions s where s.school_id=p_school_id and s.assignment_id=a.id and s.student_id=p_student_id) then
  raise exception 'This student has not submitted the online assignment' using errcode='22023';end if;
 select score into expected from schools_private.assignment_marks g where g.school_id=p_school_id and g.assignment_id=a.id and g.student_id=p_student_id;
 insert into schools_private.assignment_marks(school_id,assignment_id,student_id,score,graded_by)
 values(p_school_id,a.id,p_student_id,p_score,auth.uid())
 on conflict(school_id,assignment_id,student_id) do update set score=excluded.score,graded_by=excluded.graded_by,graded_at=statement_timestamp()
 returning score into returned;
 if expected is distinct from returned then perform schools_private.log_write(p_school_id,'assignment.grade_saved',a.id);end if;
 return jsonb_build_object('score',returned,'total',a.assignment_total_marks,'passing',a.assignment_pass_marks,
  'status',case when returned>=a.assignment_pass_marks then 'pass' else 'fail' end);
end $$;
revoke all on function public.schools_post_marked_assignment(uuid,uuid,uuid,text,text,timestamptz,timestamptz,text,numeric,numeric),
 public.schools_assignment_gradebook(uuid,uuid,integer,integer),public.schools_save_assignment_grade(uuid,uuid,uuid,numeric)
 from public,anon,authenticated,service_role;
grant execute on function public.schools_post_marked_assignment(uuid,uuid,uuid,text,text,timestamptz,timestamptz,text,numeric,numeric),
 public.schools_assignment_gradebook(uuid,uuid,integer,integer),public.schools_save_assignment_grade(uuid,uuid,uuid,numeric) to authenticated;
commit;
