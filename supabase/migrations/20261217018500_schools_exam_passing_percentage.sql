-- One passing percentage for all papers in the group; older groups intentionally stay null.
alter table public.school_exam_groups add column if not exists passing_percentage numeric
 check (passing_percentage between 0 and 100 and passing_percentage=round(passing_percentage,2));

create or replace function schools_private.manage_class_exam(p_school_id uuid,p_branch_id uuid,p_action text,p_input jsonb)
returns uuid language plpgsql security definer set search_path='' as $$
declare group_key uuid; class_key uuid; paper_key uuid; student_key uuid; title text; papers jsonb; mark numeric; pass_floor numeric;
 current_paper public.school_exams%rowtype;
begin
 if not coalesce(schools_private.academic_lead(p_school_id),false) then
  raise exception 'Exam management access required' using errcode='42501';end if;
 if p_action not in ('create','add_papers','save_mark','publish') or p_action is null
   or jsonb_typeof(p_input) is distinct from 'object' or pg_column_size(p_input)>32000 then
  raise exception 'Invalid exam request' using errcode='22023';end if;
 if p_action='create' then
  class_key:=(p_input->>'class_id')::uuid;
  title:=btrim(p_input->>'name');
  -- Missing values from pre-upgrade cached clients stay ungraded rather than assuming a threshold.
  if p_input ? 'passing_percentage' then
   if coalesce(p_input->>'passing_percentage','') !~ '^(100(\.0{1,2})?|[0-9]{1,2}(\.[0-9]{1,2})?)$' then
    raise exception 'Enter a passing percentage from 0 to 100 with up to two decimal places' using errcode='22023';
   end if;
   pass_floor:=(p_input->>'passing_percentage')::numeric;
  end if;
  if title is null or length(title) not between 1 and 100 then raise exception 'Enter an exam name' using errcode='22023';end if;
 elsif p_action='add_papers' then
  select g.id,g.class_id,g.name into group_key,class_key,title from public.school_exam_groups g
   where g.school_id=p_school_id and g.id=(p_input->>'group_id')::uuid for update;
 else
  paper_key:=(p_input->>'paper_id')::uuid;
  select * into current_paper from public.school_exams e where e.school_id=p_school_id and e.id=paper_key for update;
  class_key:=current_paper.class_id;
 end if;
 if not exists(select from public.school_classes c where c.school_id=p_school_id and c.id=class_key
  and (p_branch_id is null or c.branch_id=p_branch_id)) then
  raise exception 'Exam or class is not available in this branch' using errcode='42501';end if;

 if p_action in ('create','add_papers') then
  papers:=p_input->'papers';
  if jsonb_typeof(papers) is distinct from 'array' then raise exception 'Choose at least one subject' using errcode='22023';end if;
  if jsonb_array_length(papers) not between 1 and 50
   or exists(select from jsonb_to_recordset(papers) q(subject_id uuid,scheduled_at timestamptz)
    where q.subject_id is null or q.scheduled_at is null or not isfinite(q.scheduled_at)
      or not exists(select from public.school_class_subjects j where j.school_id=p_school_id and j.class_id=class_key and j.subject_id=q.subject_id))
   or exists(select from jsonb_to_recordset(papers) q(subject_id uuid) group by q.subject_id having count(*)>1) then
   raise exception 'Choose different subjects from this class and enter a date and time for each' using errcode='22023';
  end if;
  if p_action='create' then
   insert into public.school_exam_groups(school_id,class_id,name,passing_percentage) values(p_school_id,class_key,title,pass_floor) returning id into group_key;
  elsif exists(select from public.school_exams e join jsonb_to_recordset(papers) q(subject_id uuid) on e.subject_id=q.subject_id
    where e.school_id=p_school_id and e.group_id=group_key) then
   raise exception 'A selected subject is already in this exam' using errcode='23505';
  end if;
  insert into public.school_exams(school_id,class_id,group_id,subject_id,name,scheduled_at,published)
  select p_school_id,class_key,group_key,q.subject_id,title,q.scheduled_at,false
  from jsonb_to_recordset(papers) q(subject_id uuid,scheduled_at timestamptz);
  return group_key;
 end if;
 if p_action='save_mark' then
  student_key:=(p_input->>'student_id')::uuid;
  mark:=(p_input->>'score_percent')::numeric;
  if mark is null or mark not between 0 and 100 or round(mark,2)<>mark then
   raise exception 'Enter a percentage between 0 and 100 with up to two decimal places' using errcode='22023';end if;
  if current_paper.group_id is not null and current_paper.published then
   raise exception 'This subject’s results are already published' using errcode='55000';end if;
  if not exists(select from public.school_students st where st.school_id=p_school_id and st.id=student_key and st.class_id=class_key)
     and not exists(select from public.school_exam_results r where r.school_id=p_school_id and r.exam_id=paper_key and r.student_id=student_key) then
   raise exception 'Select a student in this class' using errcode='22023';end if;
  insert into public.school_exam_results(school_id,class_id,exam_id,student_id,score_percent)
  values(p_school_id,class_key,paper_key,student_key,mark)
  on conflict(school_id,exam_id,student_id) do update set score_percent=excluded.score_percent;
 else
  if current_paper.group_id is not null and not exists(select from public.school_exam_results r where r.school_id=p_school_id and r.exam_id=paper_key) then
   raise exception 'Record marks before publishing this subject’s results' using errcode='22023';end if;
  update public.school_exams set published=true where school_id=p_school_id and id=paper_key and not published;
 end if;
 return paper_key;
end $$;
create or replace function public.schools_exam_feed(p_school_id uuid,p_branch_id uuid,p_view text,p_limit int default 31,p_offset int default 0)
returns jsonb language sql stable security invoker set search_path='' as $$
 with ctx as (
  select schools_private.planning_zone(p_school_id) as zone
 ), papers as (
  select e.id,e.class_id,e.group_id,e.subject_id,e.name,e.scheduled_at,e.published,
   coalesce(e.results_published_at,e.scheduled_at) result_date,
   e.schedule_published_at is not null or (e.group_id is null and e.published) as date_visible,
   (e.scheduled_at at time zone ctx.zone)::date paper_day,(statement_timestamp() at time zone ctx.zone)::date today,
   ctx.zone,coalesce(s.name,'Subject') subject,coalesce(c.name,'Previous class') class_name,
   g.passing_percentage,g.created_at group_created,coalesce(g.name,e.name) exam_name, rv.state review_state,rv.submitted_at,
   cx.correction_id,cx.correction_submitted_at,
   schools_private.exam_teacher_can_manage(e.school_id,e.class_id,e.subject_id) teacher_can_mark
  from public.school_exams e cross join ctx
  left join public.school_classes c on c.school_id=e.school_id and c.id=e.class_id
  left join public.school_subjects s on s.school_id=e.school_id and s.id=e.subject_id
  left join public.school_exam_groups g on g.school_id=e.school_id and g.id=e.group_id
  left join public.school_exam_result_reviews rv on rv.school_id=e.school_id and rv.paper_id=e.id
  left join lateral schools_private.exam_pending_correction(e.school_id,e.id) cx on p_view in ('latest','review')
  where e.school_id=p_school_id and (p_branch_id is null or c.branch_id=p_branch_id)
   and (
    p_view='latest' and (schools_private.academic_lead(p_school_id) or schools_private.exam_teacher_can_manage(e.school_id,e.class_id,e.subject_id))
    or p_view='review' and (rv.state='pending' or cx.correction_id is not null) and schools_private.has_role(p_school_id,array['owner']::public.school_role[])
    or p_view in ('upcoming','history') and (e.schedule_published_at is not null or (e.group_id is null and e.published))
    or p_view='results' and e.published and exists(
     select from public.school_exam_results r where r.school_id=e.school_id and r.exam_id=e.id)
   )
 ), groups as (
  select coalesce(p.group_id,p.id) id,p.group_id is null legacy,p.class_id,p.class_name,p.exam_name name,
   p.zone as time_zone,p.passing_percentage,
   case when min(p.paper_day)<=p.today then 'ongoing' else 'upcoming' end phase,
   bool_or(p.paper_day>=p.today and not p.date_visible) has_unpublished_dates,
   case when p_view='upcoming' then min(p.scheduled_at) filter(where p.paper_day>=p.today)
     when p_view='results' then max(p.result_date) when p_view='review' then max(greatest(p.submitted_at,p.correction_submitted_at)) else coalesce(p.group_created,max(p.scheduled_at)) end sort_at,
   jsonb_agg(jsonb_build_object('id',p.id,'subject_id',p.subject_id,'subject',p.subject,'scheduled_at',p.scheduled_at,
    'published',p.published,'correction_id',p.correction_id,'correction_state',case when p.correction_id is not null then 'pending' end,'review_state',case when p_view in ('latest','review') then p.review_state end,
    'teacher_can_mark',p_view='latest' and p.teacher_can_mark,'schedule_published',p.date_visible,'result_date',case when p.published then p.result_date end)
    order by p.scheduled_at,p.subject,p.id) papers
  from papers p
  group by 1,2,3,4,5,p.group_created,p.today,p.zone,p.passing_percentage
  having p_view<>'upcoming' or max(p.paper_day)>=p.today
 ), page as (
  select * from groups order by case when p_view='upcoming' then sort_at end asc,
   case when p_view<>'upcoming' then sort_at end desc,id
  limit least(greatest(coalesce(p_limit,31),1),51) offset greatest(coalesce(p_offset,0),0)
 )
 select coalesce(jsonb_agg(to_jsonb(p) order by case when p_view='upcoming' then sort_at end asc,
  case when p_view<>'upcoming' then sort_at end desc,id),'[]'::jsonb) from page p
$$;
