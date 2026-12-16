begin;
create table schools_private.physical_assessments (
 school_id uuid not null,id uuid not null default gen_random_uuid(),class_id uuid not null,subject_id uuid not null,
 title text not null check(char_length(btrim(title)) between 1 and 120),assessed_on date not null,
 max_marks numeric(8,2) not null check(max_marks between 1 and 100000),
 passing_marks numeric(8,2) not null check(passing_marks between 1 and max_marks),
 published boolean not null default false,updated_at timestamptz not null default clock_timestamp(),primary key(school_id,id),unique(school_id,id,class_id),
 foreign key(school_id,class_id) references public.school_classes(school_id,id),
 foreign key(school_id,subject_id) references public.school_subjects(school_id,id)
);
create table schools_private.physical_assessment_pupils (
 school_id uuid not null,assessment_id uuid not null,class_id uuid not null,student_id uuid not null,
 marks numeric(8,2),missed boolean not null default false,
 check(marks is null or (marks>=0 and not missed)),primary key(school_id,assessment_id,student_id),
 foreign key(school_id,assessment_id,class_id) references schools_private.physical_assessments(school_id,id,class_id),
 foreign key(school_id,class_id,student_id) references schools_private.student_class_history(school_id,class_id,student_id),
 foreign key(school_id,student_id) references public.school_students(school_id,id)
);
create index physical_assessments_school_date on schools_private.physical_assessments(school_id,assessed_on desc,id);
create index physical_assessment_results_student on schools_private.physical_assessment_pupils(school_id,student_id,assessment_id);
alter table schools_private.physical_assessments enable row level security;
alter table schools_private.physical_assessment_pupils enable row level security;
revoke all on schools_private.physical_assessments,schools_private.physical_assessment_pupils from public,anon,authenticated;

create function schools_private.physical_result_status(marks numeric, missed boolean, passing numeric)
returns text language sql immutable set search_path='' as $$
 select case when missed then 'missed' when marks is null then 'not_recorded'
  when marks>=passing then 'pass' else 'fail' end
$$;

create function schools_private.save_physical_assessment(p_school_id uuid,p_class_id uuid,p_subject_id uuid,p_title text,p_assessed_on date,
 p_max_marks numeric,p_passing_marks numeric,p_entries jsonb,p_publish boolean,p_assessment_id uuid,p_expected_updated_at timestamptz)
returns jsonb language plpgsql security definer set search_path='' as $$
declare a_id uuid; current_revision timestamptz; item jsonb; pupil uuid; picked uuid[]:='{}'; has_missed boolean; n numeric;
begin
 if not (coalesce(schools_private.academic_lead(p_school_id),false) or schools_private.assignment_teacher(p_school_id,p_class_id,p_subject_id)) then
  raise exception 'Choose a class and subject you are assigned to' using errcode='42501';end if;
 if not exists(select from public.school_class_subjects j where j.school_id=p_school_id and j.class_id=p_class_id and j.subject_id=p_subject_id) then
  raise exception 'Subject is not linked to this class' using errcode='22023';end if;
 if p_title is null or char_length(btrim(p_title)) not between 1 and 120 or p_assessed_on is null or not isfinite(p_assessed_on)
  or p_assessed_on>(clock_timestamp() at time zone schools_private.planning_zone(p_school_id))::date
  or p_max_marks is null or p_max_marks not between 1 and 100000 or round(p_max_marks,2)<>p_max_marks
  or p_passing_marks is null or p_passing_marks not between 1 and p_max_marks or round(p_passing_marks,2)<>p_passing_marks
  or p_publish is null then
  raise exception 'Enter an assessment date no later than today and valid maximum and passing marks' using errcode='22023';end if;
 if jsonb_typeof(p_entries) is distinct from 'array' then raise exception 'Provide a marks list' using errcode='22023';end if;
 if jsonb_array_length(p_entries)>5000 then raise exception 'Too many marks in one save' using errcode='22023';end if;
 if p_assessment_id is null then
  insert into schools_private.physical_assessments(school_id,class_id,subject_id,title,assessed_on,max_marks,passing_marks)
   values(p_school_id,p_class_id,p_subject_id,btrim(p_title),p_assessed_on,p_max_marks,p_passing_marks) returning id into a_id;
  insert into schools_private.physical_assessment_pupils(school_id,assessment_id,class_id,student_id)
   select p_school_id,a_id,p_class_id,s.id from public.school_students s
   where s.school_id=p_school_id and s.class_id=p_class_id;
 else
  select x.updated_at into current_revision from schools_private.physical_assessments x
   where x.school_id=p_school_id and x.id=p_assessment_id and x.class_id=p_class_id and x.subject_id=p_subject_id and not x.published for update;
  if not found then raise exception 'Physical assessment draft not available' using errcode='42501';end if;
  if p_expected_updated_at is distinct from current_revision then
   raise exception 'Draft marks changed. Reopen the assessment before saving' using errcode='40001';end if;
  update schools_private.physical_assessments set title=btrim(p_title),assessed_on=p_assessed_on,max_marks=p_max_marks,passing_marks=p_passing_marks,updated_at=clock_timestamp()
   where school_id=p_school_id and id=p_assessment_id and class_id=p_class_id and subject_id=p_subject_id and not published
   returning id into a_id;
  if a_id is null then raise exception 'Physical assessment draft not available' using errcode='42501';end if;
  update schools_private.physical_assessment_pupils set marks=null,missed=false where school_id=p_school_id and assessment_id=a_id;
 end if;
 for item in select value from jsonb_array_elements(p_entries) loop
  if jsonb_typeof(item->'student_id') is distinct from 'string' or (item->>'student_id') !~* '^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$'
   or (item?'missed' and jsonb_typeof(item->'missed') is distinct from 'boolean')
   or (item?'marks' and jsonb_typeof(item->'marks') not in ('number','null')) then
   raise exception 'Each result needs a student and valid marks or an explicit missed flag' using errcode='22023';end if;
  pupil:=(item->>'student_id')::uuid;
  has_missed:=coalesce((item->>'missed')::boolean,false);
  n:=(item->>'marks')::numeric;
  if pupil=any(picked) or (has_missed and n is not null) or (n is not null and (n not between 0 and p_max_marks or round(n,2)<>n)) then
   raise exception 'Use one result per pupil and marks between zero and the maximum, or mark missed' using errcode='22023';end if;
  update schools_private.physical_assessment_pupils set marks=n,missed=has_missed
   where school_id=p_school_id and assessment_id=a_id and student_id=pupil;
  if not found then raise exception 'Student is not on this assessment roster' using errcode='42501';end if;
  picked:=array_append(picked,pupil);
 end loop;
 if p_publish then
  if not exists(select from schools_private.physical_assessment_pupils p where p.school_id=p_school_id and p.assessment_id=a_id)
   or exists(select from schools_private.physical_assessment_pupils p where p.school_id=p_school_id and p.assessment_id=a_id and p.marks is null and not p.missed) then
   raise exception 'Record marks or explicitly mark missed for every pupil before publishing' using errcode='22023';end if;
  update schools_private.physical_assessments set published=true where school_id=p_school_id and id=a_id;
 end if;
 perform schools_private.log_write(p_school_id,case when p_publish then 'physical_assessment.published'
   when p_assessment_id is null then 'physical_assessment.created' else 'physical_assessment.updated' end,a_id);
 return jsonb_build_object('id',a_id,'published',p_publish);
end $$;

create function schools_private.physical_assessments(p_school_id uuid,p_branch_id uuid,p_limit integer,p_offset integer)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare lead boolean:=coalesce(schools_private.academic_lead(p_school_id),false);
begin
 if not lead and not coalesce(schools_private.has_role(p_school_id,array['teacher']::public.school_role[]),false) then
  raise exception 'Physical assessments not available' using errcode='42501';end if;
 return (select coalesce(jsonb_agg(to_jsonb(x) order by x.assessed_on desc,x.id),'[]')
 from (select a.id,a.class_id,c.name as class_name,a.subject_id,s.name as subject_name,a.title,a.assessed_on,a.max_marks,a.passing_marks,a.published,a.updated_at,
  (select count(*) from schools_private.physical_assessment_pupils p where p.school_id=a.school_id and p.assessment_id=a.id) as roster_count,
  (select count(*) from schools_private.physical_assessment_pupils p where p.school_id=a.school_id and p.assessment_id=a.id and (p.marks is not null or p.missed)) as recorded_count
 from schools_private.physical_assessments a join public.school_classes c on c.school_id=a.school_id and c.id=a.class_id
 join public.school_subjects s on s.school_id=a.school_id and s.id=a.subject_id
 where a.school_id=p_school_id and (p_branch_id is null or c.branch_id=p_branch_id)
  and (lead or schools_private.assignment_teacher(a.school_id,a.class_id,a.subject_id))
 order by a.assessed_on desc,a.id limit greatest(1,least(coalesce(p_limit,100),200)) offset greatest(0,coalesce(p_offset,0))) x);
end $$;

create function schools_private.physical_assessment(p_school_id uuid,p_assessment_id uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare a schools_private.physical_assessments%rowtype; entries jsonb; recorded bigint; cls text; subj text;
begin
 select * into a from schools_private.physical_assessments x where x.school_id=p_school_id and x.id=p_assessment_id;
 if not found or not (coalesce(schools_private.academic_lead(p_school_id),false) or schools_private.assignment_teacher(p_school_id,a.class_id,a.subject_id)) then
  raise exception 'Physical assessment not available' using errcode='42501';end if;
 select c.name into cls from public.school_classes c where c.school_id=p_school_id and c.id=a.class_id;
 select s.name into subj from public.school_subjects s where s.school_id=p_school_id and s.id=a.subject_id;
 select coalesce(jsonb_agg(jsonb_build_object('student_id',p.student_id,'student_name',s.display_name,'student_number',s.student_number,'marks',p.marks,
   'missed',p.missed,'status',schools_private.physical_result_status(p.marks,p.missed,a.passing_marks)) order by lower(s.display_name),p.student_id),'[]'),
  count(*) filter(where p.marks is not null or p.missed) into entries,recorded
 from schools_private.physical_assessment_pupils p join public.school_students s on s.school_id=p.school_id and s.id=p.student_id
 where p.school_id=p_school_id and p.assessment_id=p_assessment_id;
 return (to_jsonb(a)-'school_id')||jsonb_build_object('class_name',cls,'subject_name',subj,
  'entries',entries,'roster_count',jsonb_array_length(entries),'recorded_count',recorded);
end $$;

create function schools_private.assessment_performance(p_school_id uuid,p_branch_id uuid,p_student_id uuid,p_limit integer,p_offset integer)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare lead boolean:=coalesce(schools_private.academic_lead(p_school_id),false);
 teacher boolean:=coalesce(schools_private.has_role(p_school_id,array['teacher']::public.school_role[]),false);
 pupil boolean:=coalesce(schools_private.has_role(p_school_id,array['student']::public.school_role[]),false);
 guardian boolean:=coalesce(schools_private.has_role(p_school_id,array['parent']::public.school_role[]),false);
 own_profile boolean; zone text;
begin
 if not (lead or teacher or pupil or guardian) then raise exception 'Assessment results not available' using errcode='42501';end if;
 own_profile:=pupil and p_student_id is null;
 zone:=schools_private.planning_zone(p_school_id);
 return (
 with family as (
  select s.id from public.school_students s where s.school_id=p_school_id
   and (p_student_id is null or s.id=p_student_id) and (
    (pupil and s.user_id=(select auth.uid()))
    or (not own_profile and guardian and p_student_id is not null and exists(select from schools_private.guardians g
     where g.school_id=s.school_id and g.student_id=s.id and g.guardian_user_id=(select auth.uid()))))
 ), physical as (
  select a.id as assessment_id,p.student_id,a.class_id,a.subject_id,a.title,a.assessed_on as assessment_date,
   'physical'::text as source,p.marks,a.max_marks,a.passing_marks,
   schools_private.physical_result_status(p.marks,p.missed,a.passing_marks) as status
  from schools_private.physical_assessments a join schools_private.physical_assessment_pupils p on p.school_id=a.school_id and p.assessment_id=a.id
  join public.school_classes c on c.school_id=a.school_id and c.id=a.class_id
  where a.school_id=p_school_id and (p_branch_id is null or c.branch_id=p_branch_id)
   and (p_student_id is null or p.student_id=p_student_id) and (
    (not own_profile and (lead or (teacher and schools_private.assignment_teacher(a.school_id,a.class_id,a.subject_id))))
    or (a.published and p.student_id in (select id from family)))
   and a.published
 ), online_scores as (
  select a.id as assessment_id,r.student_id,a.class_id,a.subject_id,a.title,(a.due_at at time zone zone)::date as assessment_date,
   'online'::text as source,r.score::numeric as marks,r.total::numeric as max_marks,a.passing_marks::numeric,
   case when a.passing_marks is null then 'graded' when r.score>=a.passing_marks then 'pass' else 'fail' end as status
  from public.school_assignments a join schools_private.assignment_quiz_results r on r.school_id=a.school_id and r.assignment_id=a.id
  join public.school_classes c on c.school_id=a.school_id and c.id=a.class_id
  where a.school_id=p_school_id and a.submission_type='quiz' and a.published and (p_branch_id is null or c.branch_id=p_branch_id)
   and (p_student_id is null or r.student_id=p_student_id)
   and ((not own_profile and (lead or (teacher and schools_private.assignment_teacher(a.school_id,a.class_id,a.subject_id)))) or r.student_id in (select id from family))
 ), online_missed as (
  select a.id as assessment_id,r.student_id,a.class_id,a.subject_id,a.title,(a.due_at at time zone zone)::date as assessment_date,
   'online'::text as source,null::numeric as marks,jsonb_array_length(k.questions)::numeric as max_marks,a.passing_marks::numeric,'not_attempted'::text as status
  from public.school_assignments a join schools_private.assignment_quiz_eligibility r on r.school_id=a.school_id and r.assignment_id=a.id and r.not_attempted
  join schools_private.assignment_quiz_keys k on k.school_id=a.school_id and k.assignment_id=a.id
  join public.school_classes c on c.school_id=a.school_id and c.id=a.class_id
  where a.school_id=p_school_id and a.submission_type='quiz' and a.published and (p_branch_id is null or c.branch_id=p_branch_id)
   and (p_student_id is null or r.student_id=p_student_id)
   and ((not own_profile and (lead or (teacher and schools_private.assignment_teacher(a.school_id,a.class_id,a.subject_id)))) or r.student_id in (select id from family))
   and not exists(select from schools_private.assignment_quiz_results real where real.school_id=r.school_id and real.assignment_id=r.assignment_id and real.student_id=r.student_id)
 ), combined as (
  select * from physical union all select * from online_scores union all select * from online_missed
 ), page as (
  select x.*,st.display_name as student_name,c.name as class_name,s.name as subject_name
  from combined x join public.school_students st on st.school_id=p_school_id and st.id=x.student_id
  join public.school_classes c on c.school_id=p_school_id and c.id=x.class_id
  join public.school_subjects s on s.school_id=p_school_id and s.id=x.subject_id
  order by x.assessment_date desc,x.source,x.assessment_id,x.student_id
  limit greatest(1,least(coalesce(p_limit,100),200)) offset greatest(0,coalesce(p_offset,0))
 )
 select coalesce(jsonb_agg(to_jsonb(page) order by assessment_date desc,source,assessment_id,student_id),'[]'::jsonb) from page
 );
end $$;

create function public.schools_save_physical_assessment(p_school_id uuid,p_class_id uuid,p_subject_id uuid,p_title text,p_assessed_on date,
 p_max_marks numeric,p_passing_marks numeric,p_entries jsonb,p_publish boolean default false,p_assessment_id uuid default null,
 p_expected_updated_at timestamptz default null)
returns jsonb language sql security invoker set search_path='' as $$
 select schools_private.save_physical_assessment(p_school_id,p_class_id,p_subject_id,p_title,p_assessed_on,p_max_marks,p_passing_marks,
  p_entries,p_publish,p_assessment_id,p_expected_updated_at)
$$;
create function public.schools_physical_assessments(p_school_id uuid,p_branch_id uuid default null,p_limit integer default 100,p_offset integer default 0)
returns jsonb language sql stable security invoker set search_path='' as $$
 select schools_private.physical_assessments(p_school_id,p_branch_id,p_limit,p_offset)
$$;
create function public.schools_physical_assessment(p_school_id uuid,p_assessment_id uuid)
returns jsonb language sql stable security invoker set search_path='' as $$
 select schools_private.physical_assessment(p_school_id,p_assessment_id)
$$;
create function public.schools_assessment_performance(p_school_id uuid,p_branch_id uuid default null,p_student_id uuid default null,
 p_limit integer default 100,p_offset integer default 0)
returns jsonb language sql stable security invoker set search_path='' as $$
 select schools_private.assessment_performance(p_school_id,p_branch_id,p_student_id,p_limit,p_offset)
$$;
revoke all on function schools_private.physical_result_status(numeric,boolean,numeric),
 schools_private.save_physical_assessment(uuid,uuid,uuid,text,date,numeric,numeric,jsonb,boolean,uuid,timestamptz),
 schools_private.physical_assessments(uuid,uuid,integer,integer),schools_private.physical_assessment(uuid,uuid),
 schools_private.assessment_performance(uuid,uuid,uuid,integer,integer),
 public.schools_save_physical_assessment(uuid,uuid,uuid,text,date,numeric,numeric,jsonb,boolean,uuid,timestamptz),
 public.schools_physical_assessments(uuid,uuid,integer,integer),public.schools_physical_assessment(uuid,uuid),
 public.schools_assessment_performance(uuid,uuid,uuid,integer,integer) from public,anon,authenticated;
grant execute on function schools_private.save_physical_assessment(uuid,uuid,uuid,text,date,numeric,numeric,jsonb,boolean,uuid,timestamptz),
 schools_private.physical_assessments(uuid,uuid,integer,integer),schools_private.physical_assessment(uuid,uuid),
 schools_private.assessment_performance(uuid,uuid,uuid,integer,integer),
 public.schools_save_physical_assessment(uuid,uuid,uuid,text,date,numeric,numeric,jsonb,boolean,uuid,timestamptz),
 public.schools_physical_assessments(uuid,uuid,integer,integer),public.schools_physical_assessment(uuid,uuid),
 public.schools_assessment_performance(uuid,uuid,uuid,integer,integer) to authenticated;
notify pgrst,'reload schema';
commit;
