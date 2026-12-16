begin;
-- Older published schedules; the original invoker and RLS scopes are unchanged.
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
    or p_view in ('upcoming','history') and (e.schedule_published_at is not null or (e.group_id is null and e.published))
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
commit;
