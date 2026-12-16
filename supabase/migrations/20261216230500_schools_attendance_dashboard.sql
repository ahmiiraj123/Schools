begin;

create function schools_private.attendance_count_summary(t bigint,p bigint,a bigint,l bigint,e bigint,u bigint)
returns jsonb language sql immutable set search_path='' as $$
 select jsonb_build_object('total',coalesce(t,0),'present',coalesce(p,0),'absent',coalesce(a,0),
  'late',coalesce(l,0),'excused',coalesce(e,0),'unmarked',coalesce(u,0))
$$;
revoke all on function schools_private.attendance_count_summary(bigint,bigint,bigint,bigint,bigint,bigint) from public,anon,authenticated;

create function schools_private.attendance_daily_workspace(p_school_id uuid,p_day date,p_branch_id uuid,p_class_id uuid,
 p_status text,p_limit integer,p_offset integer)
returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
 if not coalesce(schools_private.attendance_is_staff(p_school_id),false) then
  raise exception 'Daily attendance requires school administrator access' using errcode='42501';end if;
 if p_day is null or not isfinite(p_day) or coalesce(p_limit,0) not between 1 and 100 or coalesce(p_offset,-1) not between 0 and 1000000
  or (p_status is not null and p_status not in ('present','absent','late','excused','unmarked'))
  or (p_branch_id is not null and not exists(select from public.school_branches b where b.school_id=p_school_id and b.id=p_branch_id))
  or (p_class_id is not null and not exists(select from public.school_classes c where c.school_id=p_school_id and c.id=p_class_id and (p_branch_id is null or c.branch_id=p_branch_id))) then
  raise exception 'Invalid daily attendance scope, filter or page' using errcode='22023';end if;
 return (
  with class_list as materialized (
   select c.id,c.name,c.academic_year,b.name branch_name from public.school_classes c join public.school_branches b
    on b.school_id=c.school_id and b.id=c.branch_id
   where c.school_id=p_school_id and (p_branch_id is null or c.branch_id=p_branch_id)
  ), pupil_marks as materialized (
   select s.id student_id,s.class_id,s.display_name,s.student_number,coalesce(a.status,'unmarked') status
   from public.school_students s join class_list c on c.id=s.class_id
   left join public.school_attendance a on a.school_id=s.school_id and a.student_id=s.id and a.day=p_day
   where s.school_id=p_school_id
  ), class_counts as (
   select c.id,c.name,c.academic_year,c.branch_name,count(p.student_id) total,
    count(*) filter(where p.status='present') present,count(*) filter(where p.status='absent') absent,
    count(*) filter(where p.status='late') late,count(*) filter(where p.status='excused') excused,
    count(*) filter(where p.status='unmarked') unmarked
   from class_list c left join pupil_marks p on p.class_id=c.id group by c.id,c.name,c.academic_year,c.branch_name
  ), page as materialized (
   select student_id,display_name,student_number,status,class_id
   from pupil_marks where (p_class_id is null or class_id=p_class_id) and (p_status is null or status=p_status)
   order by lower(display_name),student_id limit (p_limit+1) offset p_offset
  )
  select jsonb_build_object(
   'summary',(select schools_private.attendance_count_summary(sum(total)::bigint,sum(present)::bigint,sum(absent)::bigint,sum(late)::bigint,sum(excused)::bigint,sum(unmarked)::bigint) from class_counts),
   'classes',coalesce((select jsonb_agg(jsonb_build_object('id',id,'name',name,'branch_name',branch_name,'academic_year',academic_year,
     'summary',schools_private.attendance_count_summary(total,present,absent,late,excused,unmarked))
     order by lower(branch_name),lower(name),academic_year desc,id) from class_counts),'[]'::jsonb),
   'roster',coalesce((select jsonb_agg(to_jsonb(q) order by lower(q.display_name),q.student_id) from (
    select student_id,display_name,student_number,status,class_id from page order by lower(display_name),student_id limit p_limit
   ) q),'[]'::jsonb),
   'has_more',(select count(*)>p_limit from page)
  )
 );
end $$;

create function schools_private.attendance_lesson_workspace(p_school_id uuid,p_lesson_id uuid,p_status text,p_limit integer,p_offset integer)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare lesson public.school_lessons%rowtype;
begin
 if coalesce(p_limit,0) not between 1 and 100 or coalesce(p_offset,-1) not between 0 and 1000000
  or (p_status is not null and p_status not in ('present','absent','late','excused','unmarked')) then
  raise exception 'Invalid attendance roster filter or page' using errcode='22023';end if;
 select * into lesson from public.school_lessons where school_id=p_school_id and id=p_lesson_id;
 if not found or not coalesce(schools_private.attendance_is_staff(p_school_id)
   or schools_private.attendance_owns_subject_lesson(p_school_id,lesson.class_id,lesson.teacher_user_id,lesson.subject_id),false) then
  raise exception 'Lesson attendance not authorized' using errcode='42501';end if;
 return (
  with pupil_marks as materialized (
   select s.id student_id,s.display_name,s.student_number,coalesce(a.status,'unmarked') status
   from public.school_students s left join schools_private.lesson_attendance a
    on a.school_id=s.school_id and a.lesson_id=p_lesson_id and a.student_id=s.id
   where s.school_id=p_school_id and s.class_id=lesson.class_id
  ), page as materialized (
   select student_id,display_name,student_number,status from pupil_marks
   where p_status is null or status=p_status
   order by lower(display_name),student_id limit (p_limit+1) offset p_offset
  )
  select jsonb_build_object(
   'summary',(select schools_private.attendance_count_summary(count(*),
    count(*) filter(where status='present'),count(*) filter(where status='absent'),count(*) filter(where status='late'),
    count(*) filter(where status='excused'),count(*) filter(where status='unmarked')) from pupil_marks),
   'roster',coalesce((select jsonb_agg(to_jsonb(q) order by lower(q.display_name),q.student_id) from (
    select student_id,display_name,student_number,status from page order by lower(display_name),student_id limit p_limit
   ) q),'[]'::jsonb),
   'has_more',(select count(*)>p_limit from page)
  )
 );
end $$;

revoke all on function schools_private.attendance_daily_workspace(uuid,date,uuid,uuid,text,integer,integer),
 schools_private.attendance_lesson_workspace(uuid,uuid,text,integer,integer) from public,anon,authenticated;
grant execute on function schools_private.attendance_daily_workspace(uuid,date,uuid,uuid,text,integer,integer),
 schools_private.attendance_lesson_workspace(uuid,uuid,text,integer,integer) to authenticated;

create function public.schools_attendance_daily_workspace(p_school_id uuid,p_day date,p_branch_id uuid default null,p_class_id uuid default null,
 p_status text default null,p_limit integer default 50,p_offset integer default 0)
returns jsonb language sql stable security invoker set search_path='' as $$
 select schools_private.attendance_daily_workspace(p_school_id,p_day,p_branch_id,p_class_id,p_status,p_limit,p_offset)
$$;
create function public.schools_attendance_lesson_workspace(p_school_id uuid,p_lesson_id uuid,p_status text default null,
 p_limit integer default 50,p_offset integer default 0)
returns jsonb language sql stable security invoker set search_path='' as $$
 select schools_private.attendance_lesson_workspace(p_school_id,p_lesson_id,p_status,p_limit,p_offset)
$$;
revoke all on function public.schools_attendance_daily_workspace(uuid,date,uuid,uuid,text,integer,integer),
 public.schools_attendance_lesson_workspace(uuid,uuid,text,integer,integer) from public,anon,authenticated;
grant execute on function public.schools_attendance_daily_workspace(uuid,date,uuid,uuid,text,integer,integer),
 public.schools_attendance_lesson_workspace(uuid,uuid,text,integer,integer) to authenticated;


-- Whole-day changes remain staff-only; teachers use their assigned lesson controls.
create or replace function schools_private.write_set_attendance(p_school_id uuid,p_student_id uuid,p_day date,p_status text) returns void
language plpgsql security definer set search_path='' as $$
begin
 if not schools_private.attendance_is_staff(p_school_id) then raise exception 'Daily attendance requires school administrator access' using errcode='42501'; end if;
 insert into public.school_attendance(school_id,student_id,day,status) values(p_school_id,p_student_id,p_day,p_status)
 on conflict(school_id,student_id,day) do update set status=excluded.status where public.school_attendance.status is distinct from excluded.status;
 if not found then raise exception 'Attendance unchanged'; end if;
 perform schools_private.log_write(p_school_id,'attendance.'||p_status,p_student_id);
end $$;

commit;
