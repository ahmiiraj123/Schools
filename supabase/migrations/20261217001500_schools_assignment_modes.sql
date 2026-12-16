begin;
alter table public.school_assignments add column submission_type text not null default 'online'
 check (submission_type in ('physical','online','quiz'));

create table schools_private.assignment_quiz_keys (
 school_id uuid not null,assignment_id uuid not null,questions jsonb not null,
 primary key(school_id,assignment_id),
 foreign key(school_id,assignment_id) references public.school_assignments(school_id,id) on delete cascade
);
create table schools_private.assignment_quiz_results (
 school_id uuid not null,assignment_id uuid not null,student_id uuid not null,
 score integer not null,total integer not null,check(total between 1 and 40 and score between 0 and total),
 primary key(school_id,assignment_id,student_id),
 foreign key(school_id,assignment_id,student_id)
  references public.school_assignment_submissions(school_id,assignment_id,student_id) on delete cascade
);
alter table schools_private.assignment_quiz_keys enable row level security;
alter table schools_private.assignment_quiz_results enable row level security;
revoke all on schools_private.assignment_quiz_keys,schools_private.assignment_quiz_results from public,anon,authenticated;

-- Legacy physical and written drafts stay editable. Quiz authoring is RPC-only,
-- and published assignments cannot switch submission routes or move rosters.
create function schools_private.guard_assignment_mode() returns trigger
language plpgsql set search_path='' as $$
begin
 if current_user in ('authenticated','anon') then
  if new.submission_type='quiz' or (tg_op='UPDATE' and old.submission_type='quiz') then
   raise exception 'Use the Learning form to post a quiz' using errcode='42501'; end if;
 end if;
 if tg_op='UPDATE' and old.published and (new.submission_type is distinct from old.submission_type
   or (old.submission_type='quiz' and (not new.published or
      (new.school_id,new.class_id,new.subject_id,new.id) is distinct from (old.school_id,old.class_id,old.subject_id,old.id)))) then
  raise exception 'A published assignment cannot change its submission type or quiz roster' using errcode='22023';end if;
 return new;
end $$;
revoke all on function schools_private.guard_assignment_mode() from public,anon,authenticated;
create trigger schools_assignment_mode_guard before insert or update on public.school_assignments
 for each row execute function schools_private.guard_assignment_mode();

alter policy submissions_add on public.school_assignment_submissions with check(
 schools_private.has_role(school_id,array['student']::public.school_role[])
 and exists(select from public.school_students st where st.school_id=school_assignment_submissions.school_id
  and st.id=school_assignment_submissions.student_id and st.class_id=school_assignment_submissions.class_id and st.user_id=(select auth.uid()))
 and exists(select from public.school_assignments a where a.school_id=school_assignment_submissions.school_id and a.id=school_assignment_submissions.assignment_id
  and a.class_id=school_assignment_submissions.class_id and a.submission_type='online' and a.published and a.due_at>clock_timestamp()));

-- Keep independent manager/guardian/student permissions; a teacher's review
-- comes only from the canonical subject link, not any other subject in a class.
create function schools_private.assignment_response_read(t uuid,a_id uuid,s_id uuid)
returns boolean language sql stable security definer set search_path='' as $$
 select exists(select from public.school_assignments a join public.school_students s on s.school_id=a.school_id and s.id=s_id
  where a.school_id=t and a.id=a_id and (
   schools_private.has_role(t,array['owner','principal','vice_principal','administrator']::public.school_role[])
   or schools_private.assignment_teacher(t,a.class_id,a.subject_id)
   or (a.published and ((s.user_id=(select auth.uid()) and schools_private.has_role(t,array['student']::public.school_role[]))
       or (schools_private.has_role(t,array['parent']::public.school_role[]) and exists(
        select from schools_private.guardians g where g.school_id=t and g.student_id=s.id and g.guardian_user_id=(select auth.uid())))))))
$$;
revoke all on function schools_private.assignment_response_read(uuid,uuid,uuid) from public,anon,authenticated;
grant execute on function schools_private.assignment_response_read(uuid,uuid,uuid) to authenticated;
alter policy submissions_read on public.school_assignment_submissions using(schools_private.assignment_response_read(school_id,assignment_id,student_id));
alter policy feedback_read on public.school_assignment_feedback using(schools_private.assignment_response_read(school_id,assignment_id,student_id));

-- Replace the former signature (new trailing defaults preserve its callers).
drop function public.schools_post_assignment(uuid,uuid,uuid,text,text,timestamptz,timestamptz,uuid);
create function schools_private.post_assignment_mode(p_school_id uuid,p_class_id uuid,p_subject_id uuid,p_title text,p_instructions text,
 p_due_at timestamptz,p_schedule_at timestamptz,p_assignment_id uuid,p_submission_type text,p_questions jsonb)
returns jsonb language plpgsql security definer set search_path='' as $$
declare now_at timestamptz:=clock_timestamp(); saved public.school_assignments%rowtype; q jsonb; opt jsonb; clean jsonb:='[]'; choices jsonb; correct integer;
begin
 if not (coalesce(schools_private.academic_lead(p_school_id),false) or schools_private.assignment_teacher(p_school_id,p_class_id,p_subject_id)) then
  raise exception 'Choose a class and subject you are assigned to' using errcode='42501'; end if;
 if not exists(select from public.school_class_subjects j where j.school_id=p_school_id and j.class_id=p_class_id and j.subject_id=p_subject_id) then
  raise exception 'Subject is not linked to this class' using errcode='22023';end if;
 if p_title is null or char_length(btrim(p_title)) not between 1 and 120 or p_instructions is null or char_length(p_instructions)>6000
  or p_due_at is null or not isfinite(p_due_at) or p_due_at<=now_at
  or (p_schedule_at is not null and (not isfinite(p_schedule_at) or p_schedule_at<=now_at or p_due_at<=p_schedule_at)) then
  raise exception 'Use a future deadline and schedule release before that deadline' using errcode='22023';end if;
 if p_submission_type is null or p_submission_type not in ('physical','online','quiz') then
  raise exception 'Choose a supported assignment type' using errcode='22023';end if;
 if p_submission_type='quiz' then
  if jsonb_typeof(p_questions) is distinct from 'array' or octet_length(p_questions::text)>100000 then
   raise exception 'Provide quiz questions' using errcode='22023';end if;
  if jsonb_array_length(p_questions) not between 1 and 40 then
   raise exception 'Use between 1 and 40 quiz questions' using errcode='22023';end if;
  for q in select value from jsonb_array_elements(p_questions) loop
   if jsonb_typeof(q->'prompt') is distinct from 'string' or char_length(btrim(q->>'prompt')) not between 1 and 500
    or jsonb_typeof(q->'options') is distinct from 'array' or jsonb_typeof(q->'correct_option') is distinct from 'number'
    or (q->>'correct_option') !~ '^[0-5]$' then
    raise exception 'Each quiz question needs a prompt, options and a correct choice' using errcode='22023';end if;
   correct:=(q->>'correct_option')::integer;
   if jsonb_array_length(q->'options') not between 2 and 6 or correct>=jsonb_array_length(q->'options') then
    raise exception 'Use 2 to 6 options and select a valid correct choice' using errcode='22023';end if;
   choices:='[]';
   for opt in select value from jsonb_array_elements(q->'options') loop
    if jsonb_typeof(opt) is distinct from 'string' or char_length(btrim(opt#>>'{}')) not between 1 and 240
     or choices @> jsonb_build_array(btrim(opt#>>'{}')) then
     raise exception 'Use distinct non-empty quiz options' using errcode='22023';end if;
    choices:=choices||jsonb_build_array(btrim(opt#>>'{}'));
   end loop;
   clean:=clean||jsonb_build_array(jsonb_build_object('prompt',btrim(q->>'prompt'),'options',choices,'correct_option',correct));
  end loop;
 elsif p_questions is not null then
  raise exception 'Only quizzes can contain keyed questions' using errcode='22023';
 end if;
 if p_assignment_id is null then
  insert into public.school_assignments(school_id,class_id,subject_id,title,instructions,due_at,published,scheduled_for,submission_type)
  values(p_school_id,p_class_id,p_subject_id,btrim(p_title),p_instructions,p_due_at,p_schedule_at is null,p_schedule_at,p_submission_type) returning * into saved;
 else
  update public.school_assignments set title=btrim(p_title),instructions=p_instructions,due_at=p_due_at,published=p_schedule_at is null,
   scheduled_for=p_schedule_at,submission_type=p_submission_type
  where school_id=p_school_id and id=p_assignment_id and class_id=p_class_id and subject_id=p_subject_id and not published returning * into saved;
 end if;
 if not found then raise exception 'Assignment draft not available' using errcode='42501';end if;
 if p_submission_type='quiz' then
  insert into schools_private.assignment_quiz_keys(school_id,assignment_id,questions) values(p_school_id,saved.id,clean)
  on conflict(school_id,assignment_id) do update set questions=excluded.questions;
 else
  delete from schools_private.assignment_quiz_keys where school_id=p_school_id and assignment_id=saved.id;
 end if;
 return jsonb_build_object('id',saved.id,'published',saved.published,'scheduled_for',saved.scheduled_for,'submission_type',saved.submission_type);
end $$;
create function public.schools_post_assignment(p_school_id uuid,p_class_id uuid,p_subject_id uuid,p_title text,p_instructions text,
 p_due_at timestamptz,p_schedule_at timestamptz default null,p_assignment_id uuid default null,p_submission_type text default 'online',p_questions jsonb default null)
returns jsonb language sql security invoker set search_path='' as $$
 select schools_private.post_assignment_mode(p_school_id,p_class_id,p_subject_id,p_title,p_instructions,p_due_at,p_schedule_at,p_assignment_id,p_submission_type,p_questions)
$$;
revoke all on function public.schools_post_assignment(uuid,uuid,uuid,text,text,timestamptz,timestamptz,uuid,text,jsonb),
 schools_private.post_assignment_mode(uuid,uuid,uuid,text,text,timestamptz,timestamptz,uuid,text,jsonb) from public,anon,authenticated;
grant execute on function public.schools_post_assignment(uuid,uuid,uuid,text,text,timestamptz,timestamptz,uuid,text,jsonb),
 schools_private.post_assignment_mode(uuid,uuid,uuid,text,text,timestamptz,timestamptz,uuid,text,jsonb) to authenticated;

create function schools_private.assignment_quiz(t uuid,a_id uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare a public.school_assignments%rowtype; s public.school_students%rowtype; result jsonb; questions jsonb;
begin
 if not coalesce(schools_private.has_role(t,array['student']::public.school_role[]),false) then
  raise exception 'Quiz not available' using errcode='42501';end if;
 select * into a from public.school_assignments x where x.school_id=t and x.id=a_id and x.published and x.submission_type='quiz';
 if not found then raise exception 'Quiz not available' using errcode='42501';end if;
 select st.* into s from public.school_students st where st.school_id=t and st.user_id=(select auth.uid())
  and (st.class_id=a.class_id or exists(select from schools_private.assignment_quiz_results r where r.school_id=t and r.assignment_id=a_id and r.student_id=st.id))
 order by (st.class_id=a.class_id) desc, st.id limit 1;
 if not found then raise exception 'Quiz not available' using errcode='42501';end if;
 select jsonb_build_object('score',r.score,'total',r.total) into result from schools_private.assignment_quiz_results r
  where r.school_id=t and r.assignment_id=a_id and r.student_id=s.id;
 select jsonb_agg(jsonb_build_object('prompt',q.item->'prompt','options',q.item->'options') order by q.n) into questions
 from schools_private.assignment_quiz_keys k cross join lateral jsonb_array_elements(k.questions) with ordinality q(item,n)
 where k.school_id=t and k.assignment_id=a_id;
 return jsonb_build_object('questions',coalesce(questions,'[]'::jsonb),'result',result,'can_submit',questions is not null
  and result is null and s.class_id=a.class_id and a.due_at>statement_timestamp());
end $$;

create function schools_private.submit_assignment_quiz(t uuid,a_id uuid,answers integer[])
returns jsonb language plpgsql security definer set search_path='' as $$
declare a public.school_assignments%rowtype; pupil uuid; questions jsonb; n integer; marks integer; inserted uuid;
begin
 if not coalesce(schools_private.has_role(t,array['student']::public.school_role[]),false) then
  raise exception 'Quiz not available' using errcode='42501';end if;
 select * into a from public.school_assignments x where x.school_id=t and x.id=a_id and x.published and x.submission_type='quiz' for share;
 if not found then raise exception 'Quiz not available' using errcode='42501';end if;
 select st.id into pupil from public.school_students st
 where st.school_id=t and st.class_id=a.class_id and st.user_id=(select auth.uid()) order by st.id limit 1 for share;
 if pupil is null then raise exception 'Quiz not available' using errcode='42501';end if;
 if a.due_at<=clock_timestamp() then raise exception 'The quiz deadline has passed' using errcode='22023';end if;
 select k.questions into questions from schools_private.assignment_quiz_keys k where k.school_id=t and k.assignment_id=a_id;
 n:=jsonb_array_length(questions);
 if n is null or answers is null or array_ndims(answers) is distinct from 1 or array_lower(answers,1) is distinct from 1 or cardinality(answers)<>n then
  raise exception 'Answer every quiz question before submitting' using errcode='22023';end if;
 if exists(select from jsonb_array_elements(questions) with ordinality q(item,i)
  where answers[q.i] is null or answers[q.i]<0 or answers[q.i]>=jsonb_array_length(q.item->'options')) then
  raise exception 'Select a valid choice for each quiz question' using errcode='22023';end if;
 select count(*) into marks from jsonb_array_elements(questions) with ordinality q(item,i)
  where answers[q.i]=(q.item->>'correct_option')::integer;
 insert into public.school_assignment_submissions(school_id,class_id,assignment_id,student_id,response)
 values(t,a.class_id,a_id,pupil,'Quiz submitted') on conflict(school_id,assignment_id,student_id) do nothing returning student_id into inserted;
 if inserted is null then raise exception 'This quiz was already submitted' using errcode='23505';end if;
 insert into schools_private.assignment_quiz_results values(t,a_id,pupil,marks,n);
 return jsonb_build_object('score',marks,'total',n);
end $$;

create function schools_private.assignment_quiz_review(t uuid,a_id uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare a public.school_assignments%rowtype; questions jsonb; results jsonb;
begin
 select * into a from public.school_assignments x where x.school_id=t and x.id=a_id and x.submission_type='quiz';
 if not found or not (coalesce(schools_private.academic_lead(t),false) or schools_private.assignment_teacher(t,a.class_id,a.subject_id)) then
  raise exception 'Quiz review not available' using errcode='42501';end if;
 select k.questions into questions from schools_private.assignment_quiz_keys k where k.school_id=t and k.assignment_id=a_id;
 select coalesce(jsonb_agg(jsonb_build_object('student_id',r.student_id,'student_name',st.display_name,'score',r.score,'total',r.total)
  order by lower(st.display_name),r.student_id),'[]'::jsonb) into results from schools_private.assignment_quiz_results r
 join public.school_students st on st.school_id=r.school_id and st.id=r.student_id where r.school_id=t and r.assignment_id=a_id;
 return jsonb_build_object('questions',coalesce(questions,'[]'::jsonb),'results',results);
end $$;

create function public.schools_assignment_quiz(p_school_id uuid,p_assignment_id uuid) returns jsonb
language sql stable security invoker set search_path='' as $$
 select schools_private.assignment_quiz(p_school_id,p_assignment_id)
$$;
create function public.schools_submit_assignment_quiz(p_school_id uuid,p_assignment_id uuid,p_answers integer[]) returns jsonb
language sql security invoker set search_path='' as $$
 select schools_private.submit_assignment_quiz(p_school_id,p_assignment_id,p_answers)
$$;
create function public.schools_assignment_quiz_review(p_school_id uuid,p_assignment_id uuid) returns jsonb
language sql stable security invoker set search_path='' as $$
 select schools_private.assignment_quiz_review(p_school_id,p_assignment_id)
$$;
revoke all on function public.schools_assignment_quiz(uuid,uuid),public.schools_submit_assignment_quiz(uuid,uuid,integer[]),
 public.schools_assignment_quiz_review(uuid,uuid),schools_private.assignment_quiz(uuid,uuid),
 schools_private.submit_assignment_quiz(uuid,uuid,integer[]),schools_private.assignment_quiz_review(uuid,uuid) from public,anon,authenticated;
grant execute on function public.schools_assignment_quiz(uuid,uuid),public.schools_submit_assignment_quiz(uuid,uuid,integer[]),
 public.schools_assignment_quiz_review(uuid,uuid),schools_private.assignment_quiz(uuid,uuid),
 schools_private.submit_assignment_quiz(uuid,uuid,integer[]),schools_private.assignment_quiz_review(uuid,uuid) to authenticated;
notify pgrst, 'reload schema';
commit;
