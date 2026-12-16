begin;

create table schools_private.exam_result_corrections (
 school_id uuid not null,
 paper_id uuid not null,
 id uuid not null default gen_random_uuid(),
 state text not null check(state in ('pending','applying','approved','returned')),
 reason text not null check(length(btrim(reason)) between 1 and 500),
 changes jsonb not null check(jsonb_typeof(changes)='array'),
 submitted_by uuid not null,
 submitted_at timestamptz not null default statement_timestamp(),
 decided_by uuid,
 decided_at timestamptz,
 primary key(school_id,id),
 foreign key(school_id,paper_id) references public.school_exams(school_id,id),
 check((state='pending' and decided_by is null and decided_at is null)
    or (state<>'pending' and decided_by is not null and decided_at is not null))
);
create unique index exam_result_correction_pending on schools_private.exam_result_corrections(school_id,paper_id)
 where state in ('pending','applying');
alter table schools_private.exam_result_corrections enable row level security;
revoke all on schools_private.exam_result_corrections from public,anon,authenticated;

-- 'applying' is never committed. Only the Owner RPC can transition to it,
-- while holding the paper lock; permit only an exact, audited old-to-new update.
create function schools_private.applies_exam_result_correction(t uuid,p uuid,pupil uuid,previous numeric,next_score numeric)
returns boolean language sql stable set search_path='' as $$
 select exists(select from schools_private.exam_result_corrections r
  cross join lateral jsonb_to_recordset(r.changes) c(student_id uuid,previous_score_percent numeric,score_percent numeric)
  where r.school_id=t and r.paper_id=p and r.state='applying' and r.decided_by=(select auth.uid())
   and c.student_id=pupil and c.previous_score_percent=previous and c.score_percent=next_score)
$$;
revoke all on function schools_private.applies_exam_result_correction(uuid,uuid,uuid,numeric,numeric) from public,anon,authenticated;

create or replace function schools_private.guard_grouped_exam_marks()
returns trigger language plpgsql security definer set search_path='' as $$
declare locked boolean;
begin
 if tg_op='UPDATE' and (old.school_id,old.exam_id,old.student_id,old.class_id)
  is distinct from (new.school_id,new.exam_id,new.student_id,new.class_id) then
  raise exception 'Cannot move an exam mark to a different paper, class or student' using errcode='22023';end if;
 select e.published into locked from public.school_exams e
 where e.school_id=new.school_id and e.id=new.exam_id for update;
 if locked is true then
  if tg_op='UPDATE' and schools_private.applies_exam_result_correction(new.school_id,new.exam_id,new.student_id,old.score_percent,new.score_percent)
   then return new;end if;
  raise exception 'Published marks require an owner-approved correction' using errcode='55000';
 end if;
 return new;
end $$;
create or replace function schools_private.lock_submitted_exam_marks()
returns trigger language plpgsql security definer set search_path='' as $$
begin
 perform 1 from public.school_exams e where e.school_id=new.school_id and e.id=new.exam_id for update;
 if exists(select from public.school_exam_result_reviews r where r.school_id=new.school_id and r.paper_id=new.exam_id and r.state in ('pending','approved')) then
  if tg_op='UPDATE' and schools_private.applies_exam_result_correction(new.school_id,new.exam_id,new.student_id,old.score_percent,new.score_percent)
   then return new;end if;
  raise exception 'These marks are locked for owner review or already approved' using errcode='55000';end if;
 return new;
end $$;

-- Prevent bypass by temporarily unpublishing a legacy paper as well.
create or replace function schools_private.require_exam_owner_approval()
returns trigger language plpgsql security definer set search_path='' as $$
declare review_state text;
begin
 if new.published and not old.published then
  select r.state into review_state from public.school_exam_result_reviews r where r.school_id=new.school_id and r.paper_id=new.id for update;
  if found then
   if not coalesce(schools_private.has_role(new.school_id,array['owner']::public.school_role[]),false) or review_state<>'pending' then
    raise exception 'The school owner must approve submitted teacher marks before publishing' using errcode='42501';end if;
   update public.school_exam_result_reviews set state='approved',approved_at=statement_timestamp(),approved_by=auth.uid()
    where school_id=new.school_id and paper_id=new.id;
  end if;
 end if;
 if old.published and not new.published then
  raise exception 'Approved results cannot be unpublished here' using errcode='55000';end if;
 return new;
end $$;

create function schools_private.exam_result_correction(p_school_id uuid,p_branch_id uuid,p_paper_id uuid,p_action text,p_input jsonb)
returns jsonb language plpgsql security definer set search_path='' as $$
declare p public.school_exams%rowtype; r schools_private.exam_result_corrections%rowtype; actor uuid:=auth.uid();
 teacher_ok boolean; owner_ok boolean; source jsonb; snapshot jsonb; input_reason text; changed integer; requested uuid;
begin
 if actor is null or coalesce(p_action,'') not in ('read','submit','approve','return')
    or jsonb_typeof(p_input) is distinct from 'object' or pg_column_size(p_input)>50000
 then raise exception 'Invalid exam correction request' using errcode='22023';end if;
 if p_action='read' then
  select e.* into p from public.school_exams e join public.school_classes c on c.school_id=e.school_id and c.id=e.class_id
   where e.school_id=p_school_id and e.id=p_paper_id and (p_branch_id is null or c.branch_id=p_branch_id);
 else
  select e.* into p from public.school_exams e join public.school_classes c on c.school_id=e.school_id and c.id=e.class_id
   where e.school_id=p_school_id and e.id=p_paper_id and (p_branch_id is null or c.branch_id=p_branch_id) for update of e;
 end if;
 if not found then raise exception 'Exam paper is not available' using errcode='42501';end if;
 teacher_ok:=coalesce(schools_private.exam_teacher_can_manage(p_school_id,p.class_id,p.subject_id),false);
 owner_ok:=coalesce(schools_private.has_role(p_school_id,array['owner']::public.school_role[]),false);
 if not (case when p_action='submit' then teacher_ok when p_action='read' then owner_ok or teacher_ok else owner_ok end)
 then raise exception 'You do not have access to this result correction' using errcode='42501';end if;
 if not p.published then raise exception 'Only published results can be corrected' using errcode='55000';end if;
 select q.* into r from schools_private.exam_result_corrections q
  where q.school_id=p_school_id and q.paper_id=p_paper_id and q.state='pending';
 if p_action='read' then
  if r.id is null then return null;end if;
 elsif p_action='submit' then
  perform 1 from public.school_teacher_subjects t where t.school_id=p_school_id and t.class_id=p.class_id and t.subject_id=p.subject_id and t.teacher_user_id=actor for key share;
  if not found then raise exception 'You are no longer assigned to this paper' using errcode='42501';end if;
  input_reason:=btrim(p_input->>'reason',E' \t\n\r');
  source:=p_input->'changes';
  if jsonb_typeof(p_input->'reason') is distinct from 'string' or coalesce(length(input_reason),0) not between 1 and 500
   or jsonb_typeof(source) is distinct from 'array'
  then raise exception 'Enter a reason for the correction and choose marks to change' using errcode='22023';end if;
  if jsonb_array_length(source) not between 1 and 100 then raise exception 'Choose between 1 and 100 corrections' using errcode='22023';end if;
  if exists(select from jsonb_array_elements(source) e
   where jsonb_typeof(e) is distinct from 'object' or coalesce(e->>'student_id','')!~*'^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$'
   or jsonb_typeof(e->'score_percent') is distinct from 'number')
  then raise exception 'Choose an existing pupil and valid percentage' using errcode='22023';end if;
  if exists(select from jsonb_to_recordset(source) x(student_id uuid,score_percent numeric)
    where x.score_percent not between 0 and 100 or round(x.score_percent,2)<>x.score_percent)
   or exists(select from jsonb_to_recordset(source) x(student_id uuid) group by x.student_id having count(*)>1)
  then raise exception 'Enter one percentage per pupil with up to two decimal places' using errcode='22023';end if;
  select jsonb_agg(jsonb_build_object('student_id',x.student_id,'previous_score_percent',m.score_percent,'score_percent',x.score_percent) order by x.student_id)
  into snapshot
   from jsonb_to_recordset(source) x(student_id uuid,score_percent numeric)
   join public.school_exam_results m on m.school_id=p_school_id and m.exam_id=p_paper_id and m.class_id=p.class_id and m.student_id=x.student_id
   where m.score_percent<>x.score_percent;
  if snapshot is null or jsonb_array_length(snapshot)<>jsonb_array_length(source)
  then raise exception 'Every correction must change an existing published mark' using errcode='22023';end if;
  if r.id is not null then
   if (r.submitted_by,r.reason,r.changes) is distinct from (actor,input_reason,snapshot)
   then raise exception 'There is already a correction awaiting the owner' using errcode='55000';end if;
  else
   insert into schools_private.exam_result_corrections(school_id,paper_id,state,reason,changes,submitted_by)
   values(p_school_id,p_paper_id,'pending',input_reason,snapshot,actor) returning * into r;
   perform schools_private.log_write(p_school_id,'exam.result_correction_submitted',r.id);
  end if;
 else
  if coalesce(p_input->>'correction_id','')!~*'^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$'
  then raise exception 'Select the correction to review' using errcode='22023';end if;
  requested:=(p_input->>'correction_id')::uuid;
  if r.id is distinct from requested then raise exception 'This correction is no longer pending. Refresh and review again.' using errcode='55000';end if;
  if p_action='approve' then
   if r.submitted_by=actor then raise exception 'A different school owner must approve your correction' using errcode='42501';end if;
   update schools_private.exam_result_corrections set state='applying',decided_by=actor,decided_at=statement_timestamp()
    where school_id=p_school_id and id=r.id;
   update public.school_exam_results m set score_percent=c.score_percent
   from jsonb_to_recordset(r.changes) c(student_id uuid,previous_score_percent numeric,score_percent numeric)
   where m.school_id=p_school_id and m.exam_id=p_paper_id and m.class_id=p.class_id and m.student_id=c.student_id
    and m.score_percent=c.previous_score_percent;
   get diagnostics changed=row_count;
   if changed<>jsonb_array_length(r.changes) then raise exception 'Published marks changed. Return this correction and submit a fresh request.' using errcode='55000';end if;
   update schools_private.exam_result_corrections set state='approved' where school_id=p_school_id and id=r.id returning * into r;
   perform schools_private.log_write(p_school_id,'exam.result_correction_approved',r.id);
  else
   update schools_private.exam_result_corrections set state='returned',decided_by=actor,decided_at=statement_timestamp()
   where school_id=p_school_id and id=r.id returning * into r;
   perform schools_private.log_write(p_school_id,'exam.result_correction_returned',r.id);
  end if;
 end if;
 return jsonb_build_object('id',r.id,'state',r.state,'reason',r.reason,'submitted_at',r.submitted_at,
  'changes',(select jsonb_agg(x||jsonb_build_object('student_name',coalesce(st.display_name,'Student')) order by x->>'student_id')
   from jsonb_array_elements(r.changes) x left join public.school_students st on st.school_id=p_school_id and st.id=(x->>'student_id')::uuid));
end $$;
revoke all on function schools_private.exam_result_correction(uuid,uuid,uuid,text,jsonb) from public,anon,authenticated;
grant execute on function schools_private.exam_result_correction(uuid,uuid,uuid,text,jsonb) to authenticated;
create function public.schools_exam_result_correction(p_school_id uuid,p_branch_id uuid,p_paper_id uuid,p_action text,p_input jsonb default '{}'::jsonb)
returns jsonb language sql security invoker set search_path='' as $$
 select schools_private.exam_result_correction(p_school_id,p_branch_id,p_paper_id,p_action,p_input)
$$;
revoke all on function public.schools_exam_result_correction(uuid,uuid,uuid,text,jsonb) from public,anon,authenticated;
grant execute on function public.schools_exam_result_correction(uuid,uuid,uuid,text,jsonb) to authenticated;

create function schools_private.exam_pending_correction(t uuid,p uuid)
returns table(correction_id uuid,correction_submitted_at timestamptz)
language sql stable security definer set search_path='' as $$
 select r.id,r.submitted_at from schools_private.exam_result_corrections r
 join public.school_exams e on e.school_id=r.school_id and e.id=r.paper_id
 where r.school_id=t and r.paper_id=p and r.state='pending' and
  (schools_private.has_role(t,array['owner']::public.school_role[]) or schools_private.exam_teacher_can_manage(t,e.class_id,e.subject_id))
$$;
revoke all on function schools_private.exam_pending_correction(uuid,uuid) from public,anon,authenticated;
grant execute on function schools_private.exam_pending_correction(uuid,uuid) to authenticated;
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
   g.created_at group_created,coalesce(g.name,e.name) exam_name, rv.state review_state,rv.submitted_at,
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
    or p_view='upcoming' and (e.schedule_published_at is not null or (e.group_id is null and e.published))
    or p_view='results' and e.published and exists(
     select from public.school_exam_results r where r.school_id=e.school_id and r.exam_id=e.id)
   )
 ), groups as (
  select coalesce(p.group_id,p.id) id,p.group_id is null legacy,p.class_id,p.class_name,p.exam_name name,
   p.zone as time_zone,
   case when min(p.paper_day)<=p.today then 'ongoing' else 'upcoming' end phase,
   bool_or(p.paper_day>=p.today and not p.date_visible) has_unpublished_dates,
   case when p_view='upcoming' then min(p.scheduled_at) filter(where p.paper_day>=p.today)
     when p_view='results' then max(p.result_date) when p_view='review' then max(greatest(p.submitted_at,p.correction_submitted_at)) else coalesce(p.group_created,max(p.scheduled_at)) end sort_at,
   jsonb_agg(jsonb_build_object('id',p.id,'subject_id',p.subject_id,'subject',p.subject,'scheduled_at',p.scheduled_at,
    'published',p.published,'correction_id',p.correction_id,'correction_state',case when p.correction_id is not null then 'pending' end,'review_state',case when p_view in ('latest','review') then p.review_state end,
    'teacher_can_mark',p_view='latest' and p.teacher_can_mark,'schedule_published',p.date_visible,'result_date',case when p.published then p.result_date end)
    order by p.scheduled_at,p.subject,p.id) papers
  from papers p
  group by 1,2,3,4,5,p.group_created,p.today,p.zone
  having p_view<>'upcoming' or max(p.paper_day)>=p.today
 ), page as (
  select * from groups order by case when p_view='upcoming' then sort_at end asc,
   case when p_view<>'upcoming' then sort_at end desc,id
  limit least(greatest(coalesce(p_limit,31),1),51) offset greatest(coalesce(p_offset,0),0)
 )
 select coalesce(jsonb_agg(to_jsonb(p) order by case when p_view='upcoming' then sort_at end asc,
  case when p_view<>'upcoming' then sort_at end desc,id),'[]'::jsonb) from page p
$$;
revoke all on function public.schools_exam_feed(uuid,uuid,text,int,int) from public,anon,authenticated;
grant execute on function public.schools_exam_feed(uuid,uuid,text,int,int) to authenticated;
commit;
