begin;
-- Add actual lesson counts without changing the existing daily summary.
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
  select (l.begins_at at time zone zone)::date as day,l.begins_at,l.ends_at,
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
 ), lesson_counts as (
  select day,jsonb_build_object(
   'present',count(*) filter(where status='present'),'absent',count(*) filter(where status='absent'),
   'late',count(*) filter(where status='late'),'excused',count(*) filter(where status='excused'),
   'unmarked',count(*) filter(where status is null or status not in ('present','absent','late','excused'))) as counts
  from own_lessons
  where p_period<>'year' and begins_at<=statement_timestamp() and (
   ends_at<=statement_timestamp() or status in ('present','absent','late','excused')
  )
  group by day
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
  'days',case when p_period='year' then '[]'::jsonb else (select jsonb_agg(jsonb_build_object('date',c.day,'status',c.status,'lesson_counts',
    coalesce(lc.counts,jsonb_build_object('present',0,'absent',0,'late',0,'excused',0,'unmarked',0))) order by c.day)
    from calendar c left join lesson_counts lc on lc.day=c.day) end)
 from counted
 );
end $$;
-- A single date is loaded on demand, rather than sending every period with the month.
create function public.schools_my_attendance_day(p_school_id uuid,p_day date)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare pupil_id uuid; current_class uuid; zone text; school_today date; moved boolean;
 instant timestamptz:=statement_timestamp(); day_start timestamptz; day_end timestamptz;
begin
 if auth.uid() is null or not coalesce(schools_private.has_role(p_school_id,array['student']::public.school_role[]),false) then
  raise exception 'Student attendance not available' using errcode='42501';
 end if;
 select s.id,s.class_id into pupil_id,current_class from public.school_students s
 where s.school_id=p_school_id and s.user_id=(select auth.uid());
 if not found then raise exception 'Student attendance not available' using errcode='42501';end if;
 if p_day is null or not isfinite(p_day) or p_day not between date '0002-01-01' and date '9998-12-31' then
  raise exception 'Choose a valid attendance date' using errcode='22023';
 end if;
 zone:=schools_private.planning_zone(p_school_id);
 school_today:=(instant at time zone zone)::date;
 if p_day>school_today then return jsonb_build_object('date',p_day,'time_zone',zone,'lessons','[]'::jsonb);end if;
 day_start:=(p_day::timestamp at time zone zone);
 day_end:=((p_day+1)::timestamp at time zone zone);
 select exists(select from schools_private.student_class_history h
  where h.school_id=p_school_id and h.student_id=pupil_id and h.class_id<>current_class) into moved;
 return (
  with scoped as materialized (
   select l.id,coalesce(s.name,'Lesson') subject,l.begins_at,l.ends_at,
    schools_private.visible_register_status(p_school_id,l.id,pupil_id,l.begins_at,m.status,m.teacher_draft,pub.published_at) as status
   from public.school_lessons l
   left join public.school_subjects s on s.school_id=l.school_id and s.id=l.subject_id
   left join schools_private.lesson_attendance_publications pub on pub.school_id=l.school_id and pub.lesson_id=l.id
   left join schools_private.lesson_attendance m on m.school_id=l.school_id and m.lesson_id=l.id and m.student_id=pupil_id
   where l.school_id=p_school_id and l.begins_at>=day_start and l.begins_at<day_end and l.begins_at<=instant
    and (case when pub.published_at is not null then pupil_id=any(pub.pupil_ids)
     else (l.class_id=current_class and (not moved or p_day=school_today))
      or m.student_id is not null or exists(select from schools_private.lesson_attendance_corrections x
       where x.school_id=l.school_id and x.lesson_id=l.id and x.student_id=pupil_id) end)
  )
  select jsonb_build_object('date',p_day,'time_zone',zone,'lessons',coalesce(jsonb_agg(jsonb_build_object(
   'subject',subject,'begins_at',begins_at,'ends_at',ends_at,
   'status',case when status in ('present','absent','late','excused') then status else 'unmarked' end
   ) order by begins_at,ends_at,id),'[]'::jsonb))
  from scoped where ends_at<=instant or status in ('present','absent','late','excused')
 );
end $$;
revoke all on function public.schools_my_attendance_day(uuid,date) from public,anon,authenticated,service_role;
grant execute on function public.schools_my_attendance_day(uuid,date) to authenticated;
notify pgrst,'reload schema';
commit;
