begin;
-- Read-only, administrator-only projection of the same per-pupil rollup used by Overall attendance.
create function public.schools_attendance_status_roster(p_school_id uuid,p_day date,p_branch_id uuid,
 p_class_id uuid,p_status text,p_limit integer default 50,p_offset integer default 0)
returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
 if auth.uid() is null or not coalesce(schools_private.attendance_is_staff(p_school_id),false) then
  raise exception 'Attendance roster access required' using errcode='42501';
 end if;
 if p_day is null or not isfinite(p_day)
  or (p_branch_id is not null and not exists(select from public.school_branches b where b.school_id=p_school_id and b.id=p_branch_id))
  or (p_class_id is not null and not exists(select from public.school_classes c where c.school_id=p_school_id
     and c.id=p_class_id and (p_branch_id is null or c.branch_id=p_branch_id)))
  or p_status is null or p_status not in ('total','present','late','absent','excused','unmarked')
  or coalesce(p_limit,0) not between 1 and 100 or coalesce(p_offset,-1)<0 then
  raise exception 'Invalid attendance scope or page' using errcode='22023';
 end if;
 return (
  with lessons as materialized (
   select l.id,l.class_id,l.subject_id,s.name subject_name,l.begins_at,p.published_at,p.pupil_ids
   from public.school_lessons l
   join public.school_classes c on c.school_id=l.school_id and c.id=l.class_id
   join public.school_subjects s on s.school_id=l.school_id and s.id=l.subject_id
   left join schools_private.lesson_attendance_publications p on p.school_id=l.school_id and p.lesson_id=l.id
   where l.school_id=p_school_id and l.begins_at>=p_day::timestamp at time zone 'UTC'
    and l.begins_at<(p_day+1)::timestamp at time zone 'UTC'
    and (p_branch_id is null or c.branch_id=p_branch_id)
    and (p_class_id is null or c.id=p_class_id)
  ), class_list as materialized (
   select c.id,c.name,b.name branch_name
   from public.school_classes c join public.school_branches b on b.school_id=c.school_id and b.id=c.branch_id
   where c.school_id=p_school_id and (p_branch_id is null or c.branch_id=p_branch_id)
    and (p_class_id is null or c.id=p_class_id)
  ), pupil_periods as (
   select scoped.class_id,scoped.pupil_id,
    schools_private.visible_register_status(p_school_id,l.id,scoped.pupil_id,l.begins_at,a.status,a.teacher_draft,l.published_at) status
   from (
    -- At publication, old classes keep their original pupils even after promotion.
    select l.class_id,pupil pupil_id,l.id lesson_id from lessons l cross join lateral unnest(l.pupil_ids) pupil
     join public.school_students s on s.school_id=p_school_id and s.id=pupil
    union all
    select s.class_id,s.id,l.id from public.school_students s join class_list c on c.id=s.class_id
    left join lessons l on l.class_id=s.class_id and l.published_at is null
    where s.school_id=p_school_id and (l.id is not null or not exists(
      select from lessons q where q.class_id=s.class_id and q.published_at is not null and s.id=any(q.pupil_ids)))
   ) scoped
   left join lessons l on l.id=scoped.lesson_id
   left join schools_private.lesson_attendance a on a.school_id=p_school_id and a.student_id=scoped.pupil_id and a.lesson_id=l.id
  ), per_pupil as (
   select p.pupil_id, string_agg(distinct c.name, ', ' order by c.name) class_name,
    string_agg(distinct c.branch_name, ', ' order by c.branch_name) branch_name,
    case when bool_or(p.status='present') then 'present'
      when bool_or(p.status='late') then 'late'
      when bool_or(p.status is null) then 'unmarked'
      when bool_or(p.status='absent') then 'absent' else 'excused' end status
   from pupil_periods p join class_list c on c.id=p.class_id group by p.pupil_id
  ), matched as (
   select s.id student_id,s.display_name,s.student_number,p.class_name,p.branch_name,p.status
   from per_pupil p join public.school_students s on s.school_id=p_school_id and s.id=p.pupil_id
   where p_status='total' or p.status=p_status
  ), page as (
   select * from matched order by lower(display_name),student_id
   limit (p_limit+1) offset p_offset
  )
  select jsonb_build_object('roster',coalesce((select jsonb_agg(to_jsonb(q) order by lower(q.display_name),q.student_id)
    from (select * from page order by lower(display_name),student_id limit p_limit) q),'[]'::jsonb),
   'has_more',(select count(*)>p_limit from page))
 );
end $$;
revoke all on function public.schools_attendance_status_roster(uuid,date,uuid,uuid,text,integer,integer) from public,anon,authenticated;
grant execute on function public.schools_attendance_status_roster(uuid,date,uuid,uuid,text,integer,integer) to authenticated;
notify pgrst,'reload schema';
commit;
