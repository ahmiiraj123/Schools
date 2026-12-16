-- Expand the existing tenant-scoped result feed and derive attendance trend from the same calendar evidence.
create or replace function schools_private.assessment_performance(p_school_id uuid,p_branch_id uuid,p_student_id uuid,p_limit integer,p_offset integer)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare lead boolean:=coalesce(schools_private.academic_lead(p_school_id),false);
 teacher boolean:=coalesce(schools_private.has_role(p_school_id,array['teacher']::public.school_role[]),false);
 pupil boolean:=coalesce(schools_private.has_role(p_school_id,array['student']::public.school_role[]),false);
 guardian boolean:=coalesce(schools_private.has_role(p_school_id,array['parent']::public.school_role[]),false);
 own_profile boolean; zone text;
begin
 if auth.uid() is null or not (lead or teacher or pupil or guardian) then raise exception 'Assessment results not available' using errcode='42501';end if;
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
 ), marked_assignments as (
  select a.id,r.student_id,a.class_id,a.subject_id,a.title,(r.graded_at at time zone zone)::date,
   'assignment'::text,r.score,a.assignment_total_marks,null::numeric,
   case when a.assignment_pass_marks is null then 'graded' when r.score>=a.assignment_pass_marks then 'pass' else 'fail' end
  from schools_private.assignment_marks r
  join public.school_assignments a on a.school_id=r.school_id and a.id=r.assignment_id
  join public.school_classes c on c.school_id=a.school_id and c.id=a.class_id
  where r.school_id=p_school_id and a.published and a.submission_type in ('physical','online')
   and a.assignment_total_marks is not null and (a.scheduled_for is null or a.scheduled_for<=statement_timestamp())
   and (p_branch_id is null or c.branch_id=p_branch_id)
   and (p_student_id is null or r.student_id=p_student_id)
   and (r.student_id in (select id from family) or
    (not own_profile and (lead or (teacher and schools_private.can_grade_assignment(a.school_id,a.class_id,a.subject_id)))))
 ), exams as (
  select e.id,r.student_id,e.class_id,e.subject_id,coalesce(g.name,e.name),(e.scheduled_at at time zone zone)::date,
   'exam'::text,r.score_percent,100::numeric,null::numeric,
   case when g.passing_percentage is null then 'graded' when r.score_percent>=g.passing_percentage then 'pass' else 'fail' end
  from public.school_exam_results r
  join public.school_exams e on e.school_id=r.school_id and e.id=r.exam_id
  join public.school_classes c on c.school_id=e.school_id and c.id=e.class_id
  left join public.school_exam_groups g on g.school_id=e.school_id and g.id=e.group_id
  where r.school_id=p_school_id and e.published and (p_branch_id is null or c.branch_id=p_branch_id)
   and (p_student_id is null or r.student_id=p_student_id)
   and (r.student_id in (select id from family) or
    (not own_profile and (lead or (teacher and schools_private.exam_teacher_can_manage(e.school_id,e.class_id,e.subject_id)))))
 ), combined as (
  select * from physical union all select * from online_scores union all select * from online_missed union all select * from marked_assignments union all select * from exams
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

create or replace function schools_private.my_attendance_summary(p_school_id uuid,p_period text,p_anchor date)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare pupil_id uuid; current_class uuid; zone text; school_today date; anchor_day date;
 first_day date; last_day date; evidence_end date; moved boolean;
begin
 if auth.uid() is null or not coalesce(schools_private.has_role(p_school_id,array['student']::public.school_role[]),false) then
  raise exception 'Student attendance not available' using errcode='42501';end if;
 select s.id,s.class_id into pupil_id,current_class from public.school_students s
 where s.school_id=p_school_id and s.user_id=(select auth.uid());
 if not found then raise exception 'Student attendance not available' using errcode='42501';end if;

 zone:=schools_private.planning_zone(p_school_id);
 school_today:=(statement_timestamp() at time zone zone)::date;
 anchor_day:=coalesce(p_anchor,school_today);
 if p_period is null or p_period not in ('week','month','year') or not isfinite(anchor_day)
  or anchor_day not between date '0002-01-01' and date '9998-12-31' then
  raise exception 'Choose a valid attendance date and period' using errcode='22023';end if;
 first_day:=date_trunc(p_period,anchor_day::timestamp)::date;
 last_day:=case p_period when 'week' then first_day+6 when 'month' then (first_day+interval '1 month')::date-1
  else (first_day+interval '1 year')::date-1 end;
 evidence_end:=least(last_day,school_today);
 select exists(select from schools_private.student_class_history h
  where h.school_id=p_school_id and h.student_id=pupil_id and h.class_id<>current_class) into moved;

 -- Regain former-class evidence only from the student's own mark/correction or
 -- a sealed register's frozen roster. Class history has no dated enrollment
 -- intervals, so former schedules alone cannot establish attendance.
 return (
 with own_lessons as materialized (
  select (l.begins_at at time zone zone)::date as day,
   schools_private.visible_register_status(p_school_id,l.id,pupil_id,l.begins_at,m.status,m.teacher_draft,pub.published_at) as status
  from public.school_lessons l
  left join schools_private.lesson_attendance_publications pub on pub.school_id=l.school_id and pub.lesson_id=l.id
  left join schools_private.lesson_attendance m on m.school_id=l.school_id and m.lesson_id=l.id and m.student_id=pupil_id
  where first_day<=evidence_end and l.school_id=p_school_id
   and l.begins_at>=(first_day::timestamp at time zone zone)
   and l.begins_at<((evidence_end+1)::timestamp at time zone zone)
   and (case when pub.published_at is not null then pupil_id=any(pub.pupil_ids)
    else (l.class_id=current_class and (not moved or (l.begins_at at time zone zone)::date=school_today))
     or m.student_id is not null or exists(select from schools_private.lesson_attendance_corrections x
       where x.school_id=l.school_id and x.lesson_id=l.id and x.student_id=pupil_id) end)
 ), lesson_days as (
  select l.day,case when count(l.status)=0 then null
   when bool_or(l.status='present') then 'present'
   when bool_or(l.status='late') then 'late'
   -- A hidden draft or missing period cannot mask a visible recorded
   -- mark. Never infer absence when there is no recorded absence.
   when bool_or(l.status='absent') then 'absent'
   when bool_or(l.status='excused') then 'excused'
   else 'unmarked' end as status
  from own_lessons l group by l.day
 ), calendar as (
  select first_day+g.i as day, case when first_day+g.i>school_today then 'future'
   else coalesce(ld.status,d.status,'unmarked') end as status
  from generate_series(0,last_day-first_day) g(i)
  left join lesson_days ld on ld.day=first_day+g.i
  left join public.school_attendance d on d.school_id=p_school_id and d.student_id=pupil_id and d.day=first_day+g.i
   and d.day<=school_today
 ), series as (
  select case p_period
   when 'week' then day
   when 'month' then first_day+((day-first_day)/7)*7
   else date_trunc('month',day::timestamp)::date end as bucket,
   count(*) filter(where status in ('present','late')) as attended,
   count(*) filter(where status in ('present','late','absent')) as marked
  from calendar where day<=school_today group by 1
 ), counted as (
  select count(*) filter(where status='present') as present,count(*) filter(where status='late') as late,
   count(*) filter(where status='absent') as absent,count(*) filter(where status='excused') as excused,
   count(*) filter(where status='unmarked') as unmarked
  from calendar
 )
 select jsonb_build_object('period',p_period,'anchor',anchor_day,'today',school_today,'time_zone',zone,
  'start_date',first_day,'end_date',last_day,'present',present,'late',late,'absent',absent,'excused',excused,'unmarked',unmarked,
  'marked_days',present+late+absent,'attendance_percent',round(100*(present+late)::numeric/nullif(present+late+absent,0),2),
  'trend',coalesce((select jsonb_agg(jsonb_build_object('start_date',bucket,'attended',attended,'marked',marked) order by bucket) from series),'[]'::jsonb),
  'days',case when p_period='year' then '[]'::jsonb else (select jsonb_agg(jsonb_build_object('date',day,'status',status) order by day) from calendar) end)
 from counted
 );
end $$;
