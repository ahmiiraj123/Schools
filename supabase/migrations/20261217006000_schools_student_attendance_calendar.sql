begin;

create function schools_private.my_attendance_summary(p_school_id uuid,p_period text,p_anchor date)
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
   when bool_or(l.status is null) then 'unmarked'
   when bool_or(l.status='absent') then 'absent' else 'excused' end as status
  from own_lessons l group by l.day
 ), calendar as (
  select first_day+g.i as day, case when first_day+g.i>school_today then 'future'
   else coalesce(ld.status,d.status,'unmarked') end as status
  from generate_series(0,last_day-first_day) g(i)
  left join lesson_days ld on ld.day=first_day+g.i
  left join public.school_attendance d on d.school_id=p_school_id and d.student_id=pupil_id and d.day=first_day+g.i
   and d.day<=school_today
 ), counted as (
  select count(*) filter(where status='present') as present,count(*) filter(where status='late') as late,
   count(*) filter(where status='absent') as absent,count(*) filter(where status='excused') as excused,
   count(*) filter(where status='unmarked') as unmarked
  from calendar
 )
 select jsonb_build_object('period',p_period,'anchor',anchor_day,'today',school_today,'time_zone',zone,
  'start_date',first_day,'end_date',last_day,'present',present,'late',late,'absent',absent,'excused',excused,'unmarked',unmarked,
  'marked_days',present+late+absent,'attendance_percent',round(100*(present+late)::numeric/nullif(present+late+absent,0),2),
  'days',case when p_period='year' then '[]'::jsonb else (select jsonb_agg(jsonb_build_object('date',day,'status',status) order by day) from calendar) end)
 from counted
 );
end $$;

create function public.schools_my_attendance_summary(p_school_id uuid,p_period text default 'month',p_anchor date default null)
returns jsonb language sql stable security invoker set search_path='' as $$
 select schools_private.my_attendance_summary(p_school_id,p_period,p_anchor)
$$;
revoke all on function schools_private.my_attendance_summary(uuid,text,date),public.schools_my_attendance_summary(uuid,text,date) from public,anon,authenticated;
grant execute on function schools_private.my_attendance_summary(uuid,text,date),public.schools_my_attendance_summary(uuid,text,date) to authenticated;
notify pgrst,'reload schema';
commit;
