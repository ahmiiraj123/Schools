begin;
alter table public.school_assignments add column duration_minutes integer
 check(duration_minutes is null or (submission_type='quiz' and duration_minutes between 1 and 180));

create table schools_private.assignment_quiz_attempts (
 school_id uuid not null,assignment_id uuid not null,student_id uuid not null,
 class_id uuid not null,actor_user_id uuid not null,started_at timestamptz not null,expires_at timestamptz not null,
 answers integer[] not null,finalized_at timestamptz,
 check (expires_at>started_at),
 primary key(school_id,assignment_id,student_id),
 foreign key(school_id,class_id,assignment_id) references public.school_assignments(school_id,class_id,id),
 foreign key(school_id,class_id,student_id) references schools_private.student_class_history(school_id,class_id,student_id)
);
create index assignment_quiz_attempt_expiry on schools_private.assignment_quiz_attempts(expires_at,school_id,assignment_id,student_id)
 where finalized_at is null;
alter table schools_private.assignment_quiz_attempts enable row level security;
revoke all on schools_private.assignment_quiz_attempts from public,anon,authenticated;

create function schools_private.guard_published_quiz_timer() returns trigger
language plpgsql set search_path='' as $$
begin
 if old.published and old.duration_minutes is not null and
  (new.duration_minutes is distinct from old.duration_minutes or new.due_at is distinct from old.due_at) then
  raise exception 'Published quiz timing is fixed' using errcode='22023';end if;
 return new;
end $$;
revoke all on function schools_private.guard_published_quiz_timer() from public,anon,authenticated;
create trigger schools_published_quiz_timer before update of duration_minutes,due_at on public.school_assignments
 for each row execute function schools_private.guard_published_quiz_timer();

create function schools_private.post_timed_quiz(p_school_id uuid,p_class_id uuid,p_subject_id uuid,p_title text,p_instructions text,
 p_due_at timestamptz,p_duration_minutes integer,p_questions jsonb,p_schedule_at timestamptz,p_assignment_id uuid)
returns jsonb language plpgsql security definer set search_path='' as $$
declare result jsonb;
begin
 if p_duration_minutes is null or p_duration_minutes not between 1 and 180 then
  raise exception 'Set a quiz duration between 1 and 180 minutes' using errcode='22023';end if;
 if not (coalesce(schools_private.academic_lead(p_school_id),false) or schools_private.assignment_teacher(p_school_id,p_class_id,p_subject_id)) then
  raise exception 'Choose a class and subject you are assigned to' using errcode='42501';end if;
 -- If this is an existing timed draft, set the new duration before publishing
 -- it. The timer becomes immutable as soon as the draft is published.
 if p_assignment_id is not null then
  update public.school_assignments set duration_minutes=p_duration_minutes
   where school_id=p_school_id and id=p_assignment_id and class_id=p_class_id and subject_id=p_subject_id
    and not published and submission_type='quiz';
 end if;
 result:=schools_private.post_assignment_mode(p_school_id,p_class_id,p_subject_id,p_title,p_instructions,
  p_due_at,p_schedule_at,p_assignment_id,'quiz',p_questions);
 update public.school_assignments set duration_minutes=p_duration_minutes where school_id=p_school_id and id=(result->>'id')::uuid;
 return result||jsonb_build_object('duration_minutes',p_duration_minutes);
end $$;
create function public.schools_post_timed_quiz(p_school_id uuid,p_class_id uuid,p_subject_id uuid,p_title text,p_instructions text,
 p_due_at timestamptz,p_duration_minutes integer,p_questions jsonb,p_schedule_at timestamptz default null,p_assignment_id uuid default null)
returns jsonb language sql security invoker set search_path='' as $$
 select schools_private.post_timed_quiz(p_school_id,p_class_id,p_subject_id,p_title,p_instructions,p_due_at,p_duration_minutes,p_questions,p_schedule_at,p_assignment_id)
$$;

-- The service job has no JWT. Use the actor captured at a real authenticated
-- Start, not a fabricated login or an identity supplied by a client.
create or replace function schools_private.audit_assignment_submission() returns trigger
language plpgsql security definer set search_path='' as $$
declare actor uuid:=auth.uid();
begin
 if tg_table_name='school_assignment_submissions' then
  if new.response='Quiz submitted' then
   select a.actor_user_id into actor from schools_private.assignment_quiz_attempts a
    where a.school_id=new.school_id and a.assignment_id=new.assignment_id and a.student_id=new.student_id;
   actor:=coalesce(actor,auth.uid());
  end if;
 end if;
 if actor is null then raise exception 'Authenticated actor required' using errcode='42501';end if;
 insert into schools_private.assignment_audit(actor_user_id,school_id,assignment_id,student_id,action)
 values(actor,new.school_id,new.assignment_id,new.student_id,case when tg_table_name='school_assignment_submissions' then 'submitted' else 'reviewed' end);
 return new;
end $$;

create function schools_private.finish_timed_quiz(t uuid,a_id uuid,student uuid)
returns jsonb language plpgsql security definer set search_path='' as $$
declare attempt schools_private.assignment_quiz_attempts%rowtype; q jsonb; n integer; marks integer;
begin
 select * into strict attempt from schools_private.assignment_quiz_attempts x
 where x.school_id=t and x.assignment_id=a_id and x.student_id=student for update;
 if attempt.finalized_at is not null then
  return (select jsonb_build_object('score',r.score,'total',r.total) from schools_private.assignment_quiz_results r
    where r.school_id=t and r.assignment_id=a_id and r.student_id=student);
 end if;
 select questions into strict q from schools_private.assignment_quiz_keys where school_id=t and assignment_id=a_id;
 n:=jsonb_array_length(q);
 select count(*) into marks from jsonb_array_elements(q) with ordinality j(item,i)
 where attempt.answers[j.i::integer]=(j.item->>'correct_option')::integer;
 insert into public.school_assignment_submissions(school_id,class_id,assignment_id,student_id,response)
 values(t,attempt.class_id,a_id,student,'Quiz submitted');
 insert into schools_private.assignment_quiz_results values(t,a_id,student,marks,n);
 update schools_private.assignment_quiz_attempts set finalized_at=clock_timestamp()
  where school_id=t and assignment_id=a_id and student_id=student;
 return jsonb_build_object('score',marks,'total',n);
end $$;
revoke all on function schools_private.finish_timed_quiz(uuid,uuid,uuid) from public,anon,authenticated;

alter function schools_private.assignment_quiz(uuid,uuid) rename to untimed_assignment_quiz;
alter function schools_private.submit_assignment_quiz(uuid,uuid,integer[]) rename to untimed_submit_assignment_quiz;
-- The old public wrapper now uses a new dispatch function; the two legacy
-- implementations must not remain individually callable by browser roles.
revoke all on function schools_private.untimed_assignment_quiz(uuid,uuid),
 schools_private.untimed_submit_assignment_quiz(uuid,uuid,integer[]) from public,anon,authenticated;

create function schools_private.timed_quiz_action(t uuid,a_id uuid,action text,q_index integer default null,o_index integer default null)
returns jsonb language plpgsql security definer set search_path='' as $$
declare a public.school_assignments%rowtype; pupil public.school_students%rowtype;
 attempt schools_private.assignment_quiz_attempts%rowtype; q jsonb; safe_questions jsonb:='[]'; result jsonb;
 at_time timestamptz; has_attempt boolean; in_roster boolean;
begin
 if not coalesce(schools_private.has_role(t,array['student']::public.school_role[]),false) then
  raise exception 'Quiz not available' using errcode='42501';end if;
 select * into a from public.school_assignments x where x.school_id=t and x.id=a_id and x.published and x.submission_type='quiz'
  and x.duration_minutes is not null;
 if not found then raise exception 'Timed quiz not available' using errcode='42501';end if;
 select st.* into pupil from public.school_students st
 where st.school_id=t and st.user_id=(select auth.uid()) for share;
 if not found then raise exception 'Quiz not available' using errcode='42501';end if;
 in_roster:=pupil.class_id=a.class_id;
 select * into attempt from schools_private.assignment_quiz_attempts x
  where x.school_id=t and x.assignment_id=a_id and x.student_id=pupil.id for update;
 has_attempt:=found;
 if not in_roster and not has_attempt then raise exception 'Quiz not available' using errcode='42501';end if;
 at_time:=clock_timestamp();

 if action='start' and not has_attempt then
  if at_time>=a.due_at then raise exception 'The quiz deadline has passed' using errcode='22023';end if;
  select questions into strict q from schools_private.assignment_quiz_keys where school_id=t and assignment_id=a_id;
  insert into schools_private.assignment_quiz_attempts(school_id,assignment_id,student_id,class_id,actor_user_id,started_at,expires_at,answers)
  values(t,a_id,pupil.id,pupil.class_id,auth.uid(),at_time,least(a.due_at,at_time+make_interval(mins=>a.duration_minutes)),
         array_fill(null::integer,array[jsonb_array_length(q)]))
  on conflict(school_id,assignment_id,student_id) do nothing;
  select * into strict attempt from schools_private.assignment_quiz_attempts x
   where x.school_id=t and x.assignment_id=a_id and x.student_id=pupil.id for update;
  has_attempt:=true;
 elsif action in ('save','submit') and not has_attempt then
  raise exception 'Start the quiz before submitting an answer' using errcode='22023';
 end if;

 at_time:=clock_timestamp();
 if has_attempt then
  if attempt.finalized_at is not null or at_time>=attempt.expires_at then
   result:=schools_private.finish_timed_quiz(t,a_id,pupil.id);
  elsif action='save' then
   if not in_roster then raise exception 'Quiz not available' using errcode='42501';end if;
   if q_index is null or q_index<0 or q_index>=cardinality(attempt.answers) then
    raise exception 'Select a valid question' using errcode='22023';end if;
   select questions into strict q from schools_private.assignment_quiz_keys where school_id=t and assignment_id=a_id;
   if o_index is not null and (o_index<0 or o_index>=jsonb_array_length(q->q_index->'options')) then
    raise exception 'Select a valid choice' using errcode='22023';end if;
   -- Check the clock again after validation; an expired answer is never stored.
   if clock_timestamp()>=attempt.expires_at then
    result:=schools_private.finish_timed_quiz(t,a_id,pupil.id);
   else
    update schools_private.assignment_quiz_attempts set answers[q_index+1]=o_index
     where school_id=t and assignment_id=a_id and student_id=pupil.id and clock_timestamp()<expires_at
     returning * into attempt;
    if not found then
     select * into strict attempt from schools_private.assignment_quiz_attempts x
      where x.school_id=t and x.assignment_id=a_id and x.student_id=pupil.id;
     result:=schools_private.finish_timed_quiz(t,a_id,pupil.id);
    end if;
   end if;
  elsif action='submit' then
   if not in_roster then raise exception 'Quiz not available' using errcode='42501';end if;
   result:=schools_private.finish_timed_quiz(t,a_id,pupil.id);
  end if;
  select coalesce(jsonb_agg(jsonb_build_object('prompt',j.item->'prompt','options',j.item->'options') order by j.i),'[]'::jsonb)
  into safe_questions from schools_private.assignment_quiz_keys k
  cross join lateral jsonb_array_elements(k.questions) with ordinality j(item,i)
  where k.school_id=t and k.assignment_id=a_id;
 end if;

 return jsonb_build_object('questions',safe_questions,'result',result,'duration_minutes',a.duration_minutes,
  'can_start',not has_attempt and in_roster and at_time<a.due_at,
  'can_submit',has_attempt and in_roster and result is null and at_time<attempt.expires_at,
  'server_now',at_time,'started_at',attempt.started_at,'expires_at',attempt.expires_at,
  'answers',coalesce(to_jsonb(attempt.answers),'[]'::jsonb));
end $$;
revoke all on function schools_private.timed_quiz_action(uuid,uuid,text,integer,integer) from public,anon,authenticated;

create function schools_private.assignment_quiz(t uuid,a_id uuid) returns jsonb
language plpgsql security definer set search_path='' as $$
begin
 if exists(select from public.school_assignments a where a.school_id=t and a.id=a_id and a.published and a.submission_type='quiz' and a.duration_minutes is not null) then
  return schools_private.timed_quiz_action(t,a_id,'view');
 end if;
 return schools_private.untimed_assignment_quiz(t,a_id);
end $$;
create function schools_private.submit_assignment_quiz(t uuid,a_id uuid,answers integer[]) returns jsonb
language plpgsql security definer set search_path='' as $$
begin
 if exists(select from public.school_assignments a where a.school_id=t and a.id=a_id and a.published and a.submission_type='quiz' and a.duration_minutes is not null) then
  -- A client-provided final payload cannot replace the saved answers, even
  -- when an older version of the UI sends the untimed array.
  return schools_private.timed_quiz_action(t,a_id,'submit')->'result';
 end if;
 return schools_private.untimed_submit_assignment_quiz(t,a_id,answers);
end $$;
create function schools_private.start_timed_quiz(t uuid,a_id uuid) returns jsonb
language sql security definer set search_path='' as $$select schools_private.timed_quiz_action(t,a_id,'start')$$;
create function schools_private.save_timed_quiz_answer(t uuid,a_id uuid,q integer,o integer) returns jsonb
language sql security definer set search_path='' as $$select schools_private.timed_quiz_action(t,a_id,'save',q,o)$$;

create or replace function public.schools_assignment_quiz(p_school_id uuid,p_assignment_id uuid) returns jsonb
language sql volatile security invoker set search_path='' as $$
 select schools_private.assignment_quiz(p_school_id,p_assignment_id)
$$;
create or replace function public.schools_submit_assignment_quiz(p_school_id uuid,p_assignment_id uuid,p_answers integer[]) returns jsonb
language sql security invoker set search_path='' as $$
 select schools_private.submit_assignment_quiz(p_school_id,p_assignment_id,p_answers)
$$;
create function public.schools_start_assignment_quiz(p_school_id uuid,p_assignment_id uuid) returns jsonb
language sql security invoker set search_path='' as $$
 select schools_private.start_timed_quiz(p_school_id,p_assignment_id)
$$;
create function public.schools_save_assignment_quiz_answer(p_school_id uuid,p_assignment_id uuid,p_question_index integer,p_option_index integer)
returns jsonb language sql security invoker set search_path='' as $$
 select schools_private.save_timed_quiz_answer(p_school_id,p_assignment_id,p_question_index,p_option_index)
$$;
revoke all on function schools_private.assignment_quiz(uuid,uuid),schools_private.submit_assignment_quiz(uuid,uuid,integer[]),
 schools_private.start_timed_quiz(uuid,uuid),schools_private.save_timed_quiz_answer(uuid,uuid,integer,integer),
 schools_private.post_timed_quiz(uuid,uuid,uuid,text,text,timestamptz,integer,jsonb,timestamptz,uuid),
 public.schools_assignment_quiz(uuid,uuid),public.schools_submit_assignment_quiz(uuid,uuid,integer[]),
 public.schools_start_assignment_quiz(uuid,uuid),public.schools_save_assignment_quiz_answer(uuid,uuid,integer,integer),
 public.schools_post_timed_quiz(uuid,uuid,uuid,text,text,timestamptz,integer,jsonb,timestamptz,uuid) from public,anon,authenticated;
grant execute on function schools_private.assignment_quiz(uuid,uuid),schools_private.submit_assignment_quiz(uuid,uuid,integer[]),
 schools_private.start_timed_quiz(uuid,uuid),schools_private.save_timed_quiz_answer(uuid,uuid,integer,integer),
 schools_private.post_timed_quiz(uuid,uuid,uuid,text,text,timestamptz,integer,jsonb,timestamptz,uuid),
 public.schools_assignment_quiz(uuid,uuid),public.schools_submit_assignment_quiz(uuid,uuid,integer[]),
 public.schools_start_assignment_quiz(uuid,uuid),public.schools_save_assignment_quiz_answer(uuid,uuid,integer,integer),
 public.schools_post_timed_quiz(uuid,uuid,uuid,text,text,timestamptz,integer,jsonb,timestamptz,uuid) to authenticated;

create function schools_private.finalize_expired_quizzes() returns integer
language plpgsql security definer set search_path='' as $$
declare a record; n integer:=0;
begin
 for a in select x.school_id,x.assignment_id,x.student_id from schools_private.assignment_quiz_attempts x
  where x.finalized_at is null and x.expires_at<=statement_timestamp()
  order by x.expires_at,x.school_id,x.assignment_id,x.student_id limit 500 for update skip locked
 loop
  perform schools_private.finish_timed_quiz(a.school_id,a.assignment_id,a.student_id);
  n:=n+1;
 end loop;
 return n;
end $$;
revoke all on function schools_private.finalize_expired_quizzes() from public,anon,authenticated;
do $job$
begin
 if exists(select from pg_available_extensions where name='pg_cron') and current_setting('shared_preload_libraries',true) like '%pg_cron%' then
  create extension if not exists pg_cron;
  perform cron.schedule('schools-finalize-expired-quizzes','10 seconds','select schools_private.finalize_expired_quizzes()');
 end if;
end $job$;
notify pgrst, 'reload schema';
commit;
