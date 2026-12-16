begin;

create function schools_private.attendance_subject_dashboard(p_school_id uuid,p_day date,p_branch_id uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare staff boolean:=coalesce(schools_private.attendance_is_staff(p_school_id),false);
begin
 if not staff and not coalesce(schools_private.has_role(p_school_id,array['teacher']::public.school_role[]),false) then
  raise exception 'Subject attendance dashboard access required' using errcode='42501';end if;
 if p_day is null or not isfinite(p_day)
  or (p_branch_id is not null and not exists(select from public.school_branches b where b.school_id=p_school_id and b.id=p_branch_id)) then
  raise exception 'Invalid subject attendance day or branch' using errcode='22023';end if;
 return (
  with lessons as materialized (
   select l.id,l.class_id,l.subject_id,s.name subject_name
   from public.school_lessons l
   join public.school_classes c on c.school_id=l.school_id and c.id=l.class_id
   join public.school_subjects s on s.school_id=l.school_id and s.id=l.subject_id
   where l.school_id=p_school_id and l.begins_at>=p_day::timestamp at time zone 'UTC'
    and l.begins_at<(p_day+1)::timestamp at time zone 'UTC'
    and (p_branch_id is null or c.branch_id=p_branch_id)
    and (staff or schools_private.attendance_owns_subject_lesson(l.school_id,l.class_id,l.teacher_user_id,l.subject_id))
  ), subject_list as materialized (
   select l.class_id,l.subject_id,l.subject_name from lessons l
   union
   select j.class_id,j.subject_id,s.name subject_name
   from public.school_class_subjects j
   join public.school_subjects s on s.school_id=j.school_id and s.id=j.subject_id
   join public.school_classes c on c.school_id=j.school_id and c.id=j.class_id
   where j.school_id=p_school_id and (p_branch_id is null or c.branch_id=p_branch_id)
    and (staff or schools_private.attendance_owns_subject_lesson(j.school_id,j.class_id,auth.uid(),j.subject_id))
  ), class_list as materialized (
   select c.id,c.name,c.academic_year,b.name branch_name
   from public.school_classes c join public.school_branches b on b.school_id=c.school_id and b.id=c.branch_id
   where c.school_id=p_school_id and (p_branch_id is null or c.branch_id=p_branch_id)
    and (staff or exists(select from subject_list l where l.class_id=c.id))
  ), pupil_periods as (
   select s.class_id,s.id pupil_id,l.subject_id,a.status
   from public.school_students s
   join class_list c on c.id=s.class_id
   left join lessons l on l.class_id=s.class_id
   left join schools_private.lesson_attendance a on a.school_id=s.school_id and a.student_id=s.id and a.lesson_id=l.id
   where s.school_id=p_school_id
  ), per_pupil as (
   select class_id,subject_id,grouping(subject_id) class_total,
    case when bool_or(status='present') then 'present'
      when bool_or(status='late') then 'late'
      when bool_or(status is null) then 'unmarked'
      when bool_or(status='absent') then 'absent'
      else 'excused' end status
   from pupil_periods
   group by grouping sets ((class_id,pupil_id),(class_id,subject_id,pupil_id))
  ), counted as materialized (
   select class_id,subject_id,class_total,count(*) total,
    count(*) filter(where status='present') present,
    count(*) filter(where status='absent') absent,
    count(*) filter(where status='late') late,
    count(*) filter(where status='excused') excused,
    count(*) filter(where status='unmarked') unmarked
   from per_pupil group by class_id,subject_id,class_total
  ), class_counts as materialized (
   select c.id,c.name,c.academic_year,c.branch_name,t.total,t.present,t.absent,t.late,t.excused,t.unmarked
   from class_list c left join counted t on t.class_id=c.id and t.class_total=1
  ), subject_counts as (
   select sl.class_id,jsonb_agg(jsonb_build_object('id',sl.subject_id,'name',sl.subject_name,
    'summary',schools_private.attendance_count_summary(coalesce(t.total,c.total),t.present,t.absent,t.late,t.excused,
      case when t.total is null then c.total else t.unmarked end))
    order by lower(sl.subject_name),sl.subject_id) subjects
   from subject_list sl join class_counts c on c.id=sl.class_id left join counted t on t.class_id=sl.class_id and t.subject_id=sl.subject_id and t.class_total=0
   group by sl.class_id
  )
  select jsonb_build_object(
   'summary',(select schools_private.attendance_count_summary(sum(total)::bigint,sum(present)::bigint,sum(absent)::bigint,
    sum(late)::bigint,sum(excused)::bigint,sum(unmarked)::bigint) from class_counts),
   'classes',coalesce((select jsonb_agg(jsonb_build_object('id',c.id,'name',c.name,'branch_name',c.branch_name,'academic_year',c.academic_year,
    'summary',schools_private.attendance_count_summary(c.total,c.present,c.absent,c.late,c.excused,c.unmarked),
    'subjects',coalesce(s.subjects,'[]'::jsonb))
    order by lower(c.branch_name),lower(c.name),c.academic_year desc,c.id)
    from class_counts c left join subject_counts s on s.class_id=c.id),'[]'::jsonb)
  )
 );
end $$;
revoke all on function schools_private.attendance_subject_dashboard(uuid,date,uuid) from public,anon,authenticated;
grant execute on function schools_private.attendance_subject_dashboard(uuid,date,uuid) to authenticated;
create function public.schools_attendance_subject_dashboard(p_school_id uuid,p_day date,p_branch_id uuid default null)
returns jsonb language sql stable security invoker set search_path='' as $$
 select schools_private.attendance_subject_dashboard(p_school_id,p_day,p_branch_id)
$$;
revoke all on function public.schools_attendance_subject_dashboard(uuid,date,uuid) from public,anon,authenticated;
grant execute on function public.schools_attendance_subject_dashboard(uuid,date,uuid) to authenticated;

-- Pupil and guardian view: never shares class counts or any peer row.
create function schools_private.attendance_family_rollup(p_school_id uuid,p_day date,p_branch_id uuid,p_limit integer,p_offset integer)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare pupil boolean:=coalesce(schools_private.has_role(p_school_id,array['student']::public.school_role[]),false);
 guardian boolean:=coalesce(schools_private.has_role(p_school_id,array['parent']::public.school_role[]),false);
 caller uuid:=auth.uid();
begin
 if caller is null or not (pupil or guardian) then raise exception 'Family attendance access required' using errcode='42501';end if;
 if p_day is null or not isfinite(p_day) or coalesce(p_limit,0) not between 1 and 100 or coalesce(p_offset,-1) not between 0 and 1000000
  or (p_branch_id is not null and not exists(select from public.school_branches b where b.school_id=p_school_id and b.id=p_branch_id)) then
  raise exception 'Invalid family attendance day, branch or page' using errcode='22023';end if;
 return (
  with roster as materialized (
   select s.id student_id,s.display_name,s.student_number,s.class_id
   from public.school_students s join public.school_classes c on c.school_id=s.school_id and c.id=s.class_id
   where s.school_id=p_school_id and (p_branch_id is null or c.branch_id=p_branch_id)
    and ((pupil and s.user_id=caller) or (guardian and exists(select from schools_private.guardians g
       where g.school_id=s.school_id and g.student_id=s.id and g.guardian_user_id=caller)))
   order by lower(s.display_name),s.id limit (p_limit+1) offset p_offset
  ), statuses as (
   select r.student_id,r.display_name,r.student_number,r.class_id,
    case when count(m.status)=0 then coalesce(d.status,'unmarked')
      when bool_or(m.status='present') then 'present'
      when bool_or(m.status='late') then 'late'
      when bool_or(m.status is null) then 'unmarked'
      when bool_or(m.status='absent') then 'absent'
      else 'excused' end status
   from roster r
   left join public.school_lessons l on l.school_id=p_school_id and l.class_id=r.class_id
    and l.begins_at>=p_day::timestamp at time zone 'UTC' and l.begins_at<(p_day+1)::timestamp at time zone 'UTC'
   left join schools_private.lesson_attendance m on m.school_id=p_school_id and m.lesson_id=l.id and m.student_id=r.student_id
   left join public.school_attendance d on d.school_id=p_school_id and d.student_id=r.student_id and d.day=p_day
   group by r.student_id,r.display_name,r.student_number,r.class_id,d.status
  )
  select jsonb_build_object('roster',coalesce((select jsonb_agg(to_jsonb(q) order by lower(q.display_name),q.student_id) from (
     select * from statuses order by lower(display_name),student_id limit p_limit
    ) q),'[]'::jsonb),'has_more',(select count(*)>p_limit from roster))
 );
end $$;
revoke all on function schools_private.attendance_family_rollup(uuid,date,uuid,integer,integer) from public,anon,authenticated;
grant execute on function schools_private.attendance_family_rollup(uuid,date,uuid,integer,integer) to authenticated;
create function public.schools_attendance_family_rollup(p_school_id uuid,p_day date,p_branch_id uuid default null,
 p_limit integer default 50,p_offset integer default 0)
returns jsonb language sql stable security invoker set search_path='' as $$
 select schools_private.attendance_family_rollup(p_school_id,p_day,p_branch_id,p_limit,p_offset)
$$;
revoke all on function public.schools_attendance_family_rollup(uuid,date,uuid,integer,integer) from public,anon,authenticated;
grant execute on function public.schools_attendance_family_rollup(uuid,date,uuid,integer,integer) to authenticated;

commit;
