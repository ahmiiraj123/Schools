begin;
create table schools_private.assignment_quiz_eligibility (
 school_id uuid not null,assignment_id uuid not null,student_id uuid not null,
 class_id uuid not null,student_user_id uuid not null,eligible_at timestamptz not null default clock_timestamp(),
 revoked boolean not null default false,closed_at timestamptz,not_attempted boolean not null default false,
 check(not not_attempted or (not revoked and closed_at is not null)),
 primary key(school_id,assignment_id,student_id),
 foreign key(school_id,assignment_id) references public.school_assignments(school_id,id) on delete cascade,
 foreign key(school_id,student_id) references public.school_students(school_id,id) on delete cascade
);
create index school_quiz_open_eligibility on schools_private.assignment_quiz_eligibility(school_id,assignment_id,student_id) where closed_at is null;
create index school_quiz_eligible_open_student on schools_private.assignment_quiz_eligibility(school_id,student_id) where closed_at is null;
create index school_quiz_eligible_open_account on schools_private.assignment_quiz_eligibility(school_id,student_user_id) where closed_at is null;
create index school_quiz_due_on_active on public.school_assignments(due_at,school_id,id) where published and submission_type='quiz';
alter table schools_private.assignment_quiz_eligibility enable row level security;
revoke all on schools_private.assignment_quiz_eligibility from public,anon,authenticated;

-- No backfill: the first statement that publishes each new quiz freezes its
-- eligible roster. Existing quizzes and pupils who joined later aren't failed.
create function schools_private.capture_quiz_eligibility() returns trigger
language plpgsql security definer set search_path='' as $$
begin
 if new.submission_type='quiz' and new.published and (tg_op='INSERT' or not old.published) and new.due_at>clock_timestamp() then
  insert into schools_private.assignment_quiz_eligibility(school_id,assignment_id,student_id,class_id,student_user_id)
  select new.school_id,new.id,s.id,new.class_id,s.user_id
  from public.school_students s
  join public.school_memberships m on m.school_id=s.school_id and m.user_id=s.user_id and m.role='student' and m.active
  where s.school_id=new.school_id and s.class_id=new.class_id
  on conflict(school_id,assignment_id,student_id) do nothing;
 end if;
 return null;
end $$;
revoke all on function schools_private.capture_quiz_eligibility() from public,anon,authenticated;
create trigger school_quiz_capture_eligibility after insert or update of published on public.school_assignments
 for each row execute function schools_private.capture_quiz_eligibility();

-- Conservatively remove a learner from automatic failure if role or roster
-- eligibility was interrupted before the official outcome was recorded.
create function schools_private.revoke_quiz_eligibility() returns trigger
language plpgsql security definer set search_path='' as $$
begin
 if tg_table_name='school_students' then
  if (new.class_id,new.user_id) is distinct from (old.class_id,old.user_id) then
   update schools_private.assignment_quiz_eligibility set revoked=true
    where school_id=old.school_id and student_id=old.id and closed_at is null;
  end if;
 elsif old.role='student' and old.active and (tg_op='DELETE' or not new.active
  or (new.school_id,new.user_id,new.role) is distinct from (old.school_id,old.user_id,old.role)) then
  update schools_private.assignment_quiz_eligibility set revoked=true
   where school_id=old.school_id and student_user_id=old.user_id and closed_at is null;
 end if;
 return null;
end $$;
revoke all on function schools_private.revoke_quiz_eligibility() from public,anon,authenticated;
create trigger school_quiz_revoke_roster after update of class_id,user_id on public.school_students
 for each row execute function schools_private.revoke_quiz_eligibility();
create trigger school_quiz_revoke_access after update or delete on public.school_memberships
 for each row execute function schools_private.revoke_quiz_eligibility();

-- Serialize the real activity with non-attempt closure. The regular timed
-- finalizer can still record a genuine attempt after the deadline.
create function schools_private.lock_quiz_eligibility_for_activity() returns trigger
language plpgsql security definer set search_path='' as $$
declare rejected boolean; current_due timestamptz; timed boolean;
begin
 select a.due_at,a.duration_minutes is not null into current_due,timed
  from public.school_assignments a where a.school_id=new.school_id and a.id=new.assignment_id and a.submission_type='quiz';
 if not found then return new;end if;
 select e.not_attempted into rejected from schools_private.assignment_quiz_eligibility e
  where e.school_id=new.school_id and e.assignment_id=new.assignment_id and e.student_id=new.student_id for update;
 if coalesce(rejected,false) or ((tg_table_name='assignment_quiz_attempts' or not timed) and clock_timestamp()>=current_due) then
  raise exception 'The quiz deadline has passed' using errcode='22023';end if;
 return new;
end $$;
revoke all on function schools_private.lock_quiz_eligibility_for_activity() from public,anon,authenticated;
create trigger school_quiz_attempt_before_nonattempt before insert on schools_private.assignment_quiz_attempts
 for each row execute function schools_private.lock_quiz_eligibility_for_activity();
create trigger school_quiz_submit_before_nonattempt before insert on public.school_assignment_submissions
 for each row execute function schools_private.lock_quiz_eligibility_for_activity();

-- The eligibility row is locked by the caller. Close once, checking the same
-- linked active pupil and current plan; never create a score or submission.
create function schools_private.close_quiz_eligibility(t uuid,a_id uuid,student uuid) returns boolean
language plpgsql security definer set search_path='' as $$
declare eligible schools_private.assignment_quiz_eligibility%rowtype; mark_failed boolean;
begin
 select * into eligible from schools_private.assignment_quiz_eligibility e
  where e.school_id=t and e.assignment_id=a_id and e.student_id=student for update;
 if not found then return false;end if;
 if eligible.closed_at is not null then return eligible.not_attempted;end if;
 if not exists(select from public.school_assignments a where a.school_id=t and a.id=a_id
  and a.published and a.submission_type='quiz' and a.due_at<=clock_timestamp()) then return false;end if;
 mark_failed:=not eligible.revoked
  and exists(select from public.schools s where s.id=t and s.status='active')
  and (not exists(select from schools_private.membership_enforcement e where e.enabled)
   or exists(select from public.school_plan_assignments p where p.school_id=t and p.ended_at is null
    and p.starts_on<=schools_private.membership_today() and p.ends_on>schools_private.membership_today()))
  and exists(select from public.school_students s join public.school_memberships m
    on m.school_id=s.school_id and m.user_id=s.user_id and m.role='student' and m.active
    where s.school_id=t and s.id=student and s.class_id=eligible.class_id and s.user_id=eligible.student_user_id)
  and not exists(select from public.school_assignment_submissions s where s.school_id=t and s.assignment_id=a_id and s.student_id=student)
  and not exists(select from schools_private.assignment_quiz_attempts a where a.school_id=t and a.assignment_id=a_id and a.student_id=student);
 update schools_private.assignment_quiz_eligibility set closed_at=clock_timestamp(),not_attempted=mark_failed
  where school_id=t and assignment_id=a_id and student_id=student;
 return mark_failed;
end $$;
revoke all on function schools_private.close_quiz_eligibility(uuid,uuid,uuid) from public,anon,authenticated;

create function schools_private.finalize_quiz_non_attempts() returns integer
language plpgsql security definer set search_path='' as $$
declare next_row record; n integer:=0;
begin
 for next_row in select e.school_id,e.assignment_id,e.student_id
 from public.school_assignments a join schools_private.assignment_quiz_eligibility e on e.school_id=a.school_id and e.assignment_id=a.id
 where a.published and a.submission_type='quiz' and a.due_at<=statement_timestamp() and e.closed_at is null
 order by a.due_at,e.school_id,e.assignment_id,e.student_id limit 1000 for update of e skip locked
 loop
  if schools_private.close_quiz_eligibility(next_row.school_id,next_row.assignment_id,next_row.student_id) then n:=n+1;end if;
 end loop;
 return n;
end $$;
revoke all on function schools_private.finalize_quiz_non_attempts() from public,anon,authenticated;

create function schools_private.own_quiz_non_attempt(t uuid,a_id uuid) returns boolean
language sql stable security definer set search_path='' as $$
 select schools_private.has_role(t,array['student']::public.school_role[])
  and exists(select from schools_private.assignment_quiz_eligibility e join public.school_students s
   on s.school_id=e.school_id and s.id=e.student_id
   where e.school_id=t and e.assignment_id=a_id and e.not_attempted and e.student_user_id=(select auth.uid())
    and s.user_id=e.student_user_id and not exists(select from public.school_assignment_submissions x
     where x.school_id=e.school_id and x.assignment_id=e.assignment_id and x.student_id=e.student_id))
$$;
revoke all on function schools_private.own_quiz_non_attempt(uuid,uuid) from public,anon,authenticated;
grant execute on function schools_private.own_quiz_non_attempt(uuid,uuid) to authenticated;
create policy own_quiz_non_attempt_read on public.school_assignments for select to authenticated using(
 published and submission_type='quiz' and schools_private.own_quiz_non_attempt(school_id,id));

alter function schools_private.assignment_quiz(uuid,uuid) rename to assignment_quiz_before_non_attempt;
alter function schools_private.assignment_quiz_review(uuid,uuid) rename to assignment_quiz_review_before_non_attempt;
revoke all on function schools_private.assignment_quiz_before_non_attempt(uuid,uuid),
 schools_private.assignment_quiz_review_before_non_attempt(uuid,uuid) from public,anon,authenticated;

create function schools_private.assignment_quiz(t uuid,a_id uuid) returns jsonb
language plpgsql security definer set search_path='' as $$
declare a public.school_assignments%rowtype; n integer;
begin
 if schools_private.own_quiz_non_attempt(t,a_id) then
  select * into a from public.school_assignments x where x.school_id=t and x.id=a_id and x.published and x.submission_type='quiz';
  if found then
   select jsonb_array_length(k.questions) into n from schools_private.assignment_quiz_keys k where k.school_id=t and k.assignment_id=a_id;
   return jsonb_build_object('questions','[]'::jsonb,'answers','[]'::jsonb,'can_submit',false,'can_start',false,'duration_minutes',a.duration_minutes,
    'started_at',null,'expires_at',null,'server_now',clock_timestamp(),'result',jsonb_build_object('status','not_attempted','score',null,'total',n));
  end if;
 end if;
 return schools_private.assignment_quiz_before_non_attempt(t,a_id);
end $$;

alter table public.school_assignments add column passing_marks integer
 check(passing_marks is null or (submission_type='quiz' and passing_marks between 1 and 40));
create function schools_private.guard_quiz_passing_marks() returns trigger
language plpgsql set search_path='' as $$
begin
 if old.published and old.passing_marks is not null and new.passing_marks is distinct from old.passing_marks then
  raise exception 'Published quiz passing marks cannot change' using errcode='22023';end if;
 return new;
end $$;
revoke all on function schools_private.guard_quiz_passing_marks() from public,anon,authenticated;
create trigger school_quiz_passing_marks_guard before update of passing_marks on public.school_assignments
 for each row execute function schools_private.guard_quiz_passing_marks();

create function schools_private.guard_quiz_key_passing_marks() returns trigger
language plpgsql set search_path='' as $$
begin
 if exists(select from public.school_assignments a where a.school_id=new.school_id and a.id=new.assignment_id
  and a.passing_marks>jsonb_array_length(new.questions)) then
  raise exception 'Passing marks cannot exceed the number of questions' using errcode='22023';end if;
 return new;
end $$;
revoke all on function schools_private.guard_quiz_key_passing_marks() from public,anon,authenticated;
create trigger school_quiz_key_passing_marks_guard before insert or update of questions on schools_private.assignment_quiz_keys
 for each row execute function schools_private.guard_quiz_key_passing_marks();

create function schools_private.post_quiz_with_rules(p_school_id uuid,p_class_id uuid,p_subject_id uuid,p_title text,p_instructions text,
 p_due_at timestamptz,p_questions jsonb,p_passing_marks integer,p_duration_minutes integer,p_schedule_at timestamptz,p_assignment_id uuid)
returns jsonb language plpgsql security definer set search_path='' as $$
declare result jsonb;
begin
 if not (coalesce(schools_private.academic_lead(p_school_id),false) or schools_private.assignment_teacher(p_school_id,p_class_id,p_subject_id)) then
  raise exception 'Choose a class and subject you are assigned to' using errcode='42501';end if;
 if p_passing_marks is not null then
  if jsonb_typeof(p_questions) is distinct from 'array' then raise exception 'Provide quiz questions' using errcode='22023';end if;
  if p_passing_marks<1 or p_passing_marks>jsonb_array_length(p_questions) then
   raise exception 'Passing marks must be between 1 and the number of questions' using errcode='22023';end if;
 end if;
 if p_assignment_id is not null then
  update public.school_assignments set passing_marks=p_passing_marks,duration_minutes=p_duration_minutes
   where school_id=p_school_id and id=p_assignment_id and class_id=p_class_id and subject_id=p_subject_id and submission_type='quiz' and not published;
 end if;
 if p_duration_minutes is not null then
  result:=schools_private.post_timed_quiz(p_school_id,p_class_id,p_subject_id,p_title,p_instructions,p_due_at,p_duration_minutes,p_questions,p_schedule_at,p_assignment_id);
 else
  result:=schools_private.post_assignment_mode(p_school_id,p_class_id,p_subject_id,p_title,p_instructions,
   p_due_at,p_schedule_at,p_assignment_id,'quiz',p_questions);
 end if;
 update public.school_assignments set passing_marks=p_passing_marks where school_id=p_school_id and id=(result->>'id')::uuid;
 return result||jsonb_build_object('passing_marks',p_passing_marks);
end $$;
create function public.schools_post_quiz_with_rules(p_school_id uuid,p_class_id uuid,p_subject_id uuid,p_title text,p_instructions text,
 p_due_at timestamptz,p_questions jsonb,p_passing_marks integer default null,p_duration_minutes integer default null,
 p_schedule_at timestamptz default null,p_assignment_id uuid default null)
returns jsonb language sql security invoker set search_path='' as $$
 select schools_private.post_quiz_with_rules(p_school_id,p_class_id,p_subject_id,p_title,p_instructions,p_due_at,p_questions,
   p_passing_marks,p_duration_minutes,p_schedule_at,p_assignment_id)
$$;
revoke all on function public.schools_post_quiz_with_rules(uuid,uuid,uuid,text,text,timestamptz,jsonb,integer,integer,timestamptz,uuid),
 schools_private.post_quiz_with_rules(uuid,uuid,uuid,text,text,timestamptz,jsonb,integer,integer,timestamptz,uuid) from public,anon,authenticated;
grant execute on function public.schools_post_quiz_with_rules(uuid,uuid,uuid,text,text,timestamptz,jsonb,integer,integer,timestamptz,uuid),
 schools_private.post_quiz_with_rules(uuid,uuid,uuid,text,text,timestamptz,jsonb,integer,integer,timestamptz,uuid) to authenticated;

create function schools_private.quiz_result_with_passing(result jsonb, threshold integer) returns jsonb
language sql immutable set search_path='' as $$
 select case when threshold is null or jsonb_typeof(result) is distinct from 'object' then result
   when result->>'status'='not_attempted' then result||jsonb_build_object('passing_marks',threshold)
   else result||jsonb_build_object('passing_marks',threshold,'status',case when (result->>'score')::integer>=threshold then 'pass' else 'fail' end) end
$$;
revoke all on function schools_private.quiz_result_with_passing(jsonb,integer) from public,anon,authenticated;

-- All public student paths (final submit, reopen and timed expiry while an
-- answer is in flight) apply the exact same published threshold.
create function schools_private.quiz_student_rpc_with_passing(t uuid,a_id uuid,operation text,q integer,o integer,selections integer[])
returns jsonb language plpgsql security definer set search_path='' as $$
declare v jsonb; threshold integer;
begin
 case operation
  when 'view' then v:=schools_private.assignment_quiz(t,a_id);
  when 'start' then v:=schools_private.start_timed_quiz(t,a_id);
  when 'save' then v:=schools_private.save_timed_quiz_answer(t,a_id,q,o);
  when 'submit' then v:=schools_private.submit_assignment_quiz(t,a_id,selections);
  else raise exception 'Quiz action not available' using errcode='22023';
 end case;
 select a.passing_marks into threshold from public.school_assignments a where a.school_id=t and a.id=a_id;
 if operation='submit' then return schools_private.quiz_result_with_passing(v,threshold);end if;
 return jsonb_set(v,'{result}',coalesce(schools_private.quiz_result_with_passing(v->'result',threshold),'null'::jsonb))
   ||jsonb_build_object('passing_marks',threshold);
end $$;
revoke all on function schools_private.quiz_student_rpc_with_passing(uuid,uuid,text,integer,integer,integer[]) from public,anon,authenticated;
grant execute on function schools_private.quiz_student_rpc_with_passing(uuid,uuid,text,integer,integer,integer[]) to authenticated;

create or replace function public.schools_assignment_quiz(p_school_id uuid,p_assignment_id uuid) returns jsonb
language sql volatile security invoker set search_path='' as $$
 select schools_private.quiz_student_rpc_with_passing(p_school_id,p_assignment_id,'view',null,null,null)
$$;
create or replace function public.schools_start_assignment_quiz(p_school_id uuid,p_assignment_id uuid) returns jsonb
language sql security invoker set search_path='' as $$
 select schools_private.quiz_student_rpc_with_passing(p_school_id,p_assignment_id,'start',null,null,null)
$$;
create or replace function public.schools_save_assignment_quiz_answer(p_school_id uuid,p_assignment_id uuid,p_question_index integer,p_option_index integer)
returns jsonb language sql security invoker set search_path='' as $$
 select schools_private.quiz_student_rpc_with_passing(p_school_id,p_assignment_id,'save',p_question_index,p_option_index,null)
$$;
create or replace function public.schools_submit_assignment_quiz(p_school_id uuid,p_assignment_id uuid,p_answers integer[]) returns jsonb
language sql security invoker set search_path='' as $$
 select schools_private.quiz_student_rpc_with_passing(p_school_id,p_assignment_id,'submit',null,null,p_answers)
$$;

create function schools_private.assignment_quiz_review(t uuid,a_id uuid) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare original jsonb; extras jsonb; threshold integer; all_results jsonb;
begin
 original:=schools_private.assignment_quiz_review_before_non_attempt(t,a_id);
 select coalesce(jsonb_agg(jsonb_build_object('student_id',e.student_id,'student_name',s.display_name,'status','not_attempted',
   'score',null,'total',jsonb_array_length(original->'questions')) order by lower(s.display_name),e.student_id),'[]'::jsonb) into extras
 from schools_private.assignment_quiz_eligibility e join public.school_students s on s.school_id=e.school_id and s.id=e.student_id
 where e.school_id=t and e.assignment_id=a_id and e.not_attempted and not exists(select from public.school_assignment_submissions x
  where x.school_id=e.school_id and x.assignment_id=e.assignment_id and x.student_id=e.student_id);
 select passing_marks into threshold from public.school_assignments a where a.school_id=t and a.id=a_id;
 select coalesce(jsonb_agg(schools_private.quiz_result_with_passing(r.item,threshold) order by r.i),'[]'::jsonb) into all_results
 from jsonb_array_elements((original->'results')||extras) with ordinality r(item,i);
 return jsonb_set(original,'{results}',all_results)||jsonb_build_object('passing_marks',threshold);
end $$;
revoke all on function schools_private.assignment_quiz(uuid,uuid),schools_private.assignment_quiz_review(uuid,uuid) from public,anon,authenticated;
grant execute on function schools_private.assignment_quiz(uuid,uuid),schools_private.assignment_quiz_review(uuid,uuid) to authenticated;
create or replace function public.schools_assignment_quiz_review(p_school_id uuid,p_assignment_id uuid) returns jsonb
language sql stable security invoker set search_path='' as $$
 select schools_private.assignment_quiz_review(p_school_id,p_assignment_id)
$$;
do $job$
begin
 if exists(select from pg_available_extensions where name='pg_cron') and current_setting('shared_preload_libraries',true) like '%pg_cron%' then
  create extension if not exists pg_cron;
  perform cron.schedule('schools-finalize-quiz-non-attempts','10 seconds','select schools_private.finalize_quiz_non_attempts()');
 end if;
end $job$;
notify pgrst,'reload schema';
commit;
