begin;
alter table public.school_assignments add constraint school_assignment_class_identity unique(school_id,class_id,id);
create table public.school_assignment_submissions(
 school_id uuid not null,class_id uuid not null,assignment_id uuid not null,student_id uuid not null,
 response text not null check(length(trim(response)) between 1 and 8000),
 submitted_at timestamptz not null default clock_timestamp(),primary key(school_id,assignment_id,student_id),
 unique(school_id,class_id,assignment_id,student_id),
 foreign key(school_id,class_id,assignment_id) references public.school_assignments(school_id,class_id,id),
 foreign key(school_id,class_id,student_id) references public.school_students(school_id,class_id,id));
create table public.school_assignment_feedback(
 school_id uuid not null,class_id uuid not null,assignment_id uuid not null,student_id uuid not null,
 feedback text not null check(length(trim(feedback)) between 1 and 4000),
 reviewed_at timestamptz not null default clock_timestamp(), primary key(school_id,assignment_id,student_id),
 foreign key(school_id,class_id,assignment_id,student_id) references public.school_assignment_submissions(school_id,class_id,assignment_id,student_id));
create index school_assignment_submissions_student on public.school_assignment_submissions(school_id,student_id);
create index school_assignment_feedback_student on public.school_assignment_feedback(school_id,student_id);
create table schools_private.assignment_audit(
 id bigint generated always as identity primary key,
 actor_user_id uuid not null, school_id uuid not null, assignment_id uuid not null,student_id uuid not null,
 action text not null check(action in ('submitted','reviewed')),occurred_at timestamptz not null default clock_timestamp());
alter table schools_private.assignment_audit enable row level security;
revoke all on schools_private.assignment_audit from public,anon,authenticated;
create function schools_private.audit_assignment_submission() returns trigger
 language plpgsql security definer set search_path='' as $$
 declare actor uuid := auth.uid();
 begin
  if actor is null then raise exception 'Authenticated actor required' using errcode='42501'; end if;
  insert into schools_private.assignment_audit(actor_user_id,school_id,assignment_id,student_id,action)
  values(actor,new.school_id,new.assignment_id,new.student_id,case when tg_table_name='school_assignment_submissions' then 'submitted' else 'reviewed' end);
  return new;
 end;
 $$;
revoke all on function schools_private.audit_assignment_submission() from public,anon,authenticated;
create trigger audit_assignment_response after insert on public.school_assignment_submissions for each row execute function schools_private.audit_assignment_submission();
create trigger audit_assignment_feedback after insert on public.school_assignment_feedback for each row execute function schools_private.audit_assignment_submission();
alter table public.school_assignment_submissions enable row level security;
alter table public.school_assignment_feedback enable row level security;
revoke all on public.school_assignment_submissions,public.school_assignment_feedback from public,anon,authenticated;
grant select on public.school_assignment_submissions, public.school_assignment_feedback to authenticated;
grant insert(school_id,class_id,assignment_id,student_id,response) on public.school_assignment_submissions to authenticated;
grant insert(school_id,class_id,assignment_id,student_id,feedback) on public.school_assignment_feedback to authenticated;
create policy submissions_read on public.school_assignment_submissions for select to authenticated using(schools_private.can_read_student(school_id,student_id));
create policy feedback_read on public.school_assignment_feedback for select to authenticated using(schools_private.can_read_student(school_id,student_id));
create policy submissions_add on public.school_assignment_submissions for insert to authenticated with check(
 schools_private.has_role(school_id,array['student']::public.school_role[])
 and exists(select 1 from public.school_students st where st.school_id=school_assignment_submissions.school_id and st.id=school_assignment_submissions.student_id and st.class_id=school_assignment_submissions.class_id and st.user_id=(select auth.uid()))
 and exists(select 1 from public.school_assignments a where a.school_id=school_assignment_submissions.school_id and a.id=school_assignment_submissions.assignment_id and a.class_id=school_assignment_submissions.class_id and a.published and a.due_at>clock_timestamp()));
create policy feedback_add on public.school_assignment_feedback for insert to authenticated with check(
 schools_private.academic_teacher(school_id,class_id));
commit;
