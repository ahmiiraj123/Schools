begin;
-- Student-only view; do not expose staff records, identities, or individual registers.
create function public.schools_my_class_details(p_school_id uuid,p_expected_class_id uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare
 actor uuid:=auth.uid(); pupil uuid; own_class uuid; moved boolean;
 zone text; now_at timestamptz:=statement_timestamp(); local_day date; first_day date;
begin
 if actor is null or not coalesce(schools_private.has_role(p_school_id,array['student']::public.school_role[]),false) then
  raise exception 'Student access required.' using errcode='42501';
 end if;
 select case when count(*)=1 then min(id::text)::uuid end,
  case when count(*)=1 then min(class_id::text)::uuid end into pupil,own_class
 from public.school_students where school_id=p_school_id and user_id=actor;
 if pupil is null or own_class is null or own_class is distinct from p_expected_class_id then
  raise exception 'Own class required.' using errcode='42501';
 end if;
 zone:=schools_private.planning_zone(p_school_id);
 local_day:=(now_at at time zone zone)::date;
 first_day:=date_trunc('month',local_day::timestamp)::date;
 select exists(select from schools_private.student_class_history h
  where h.school_id=p_school_id and h.student_id=pupil and h.class_id<>own_class) into moved;
 return (
  with subjects as (
   select s.name,coalesce((select jsonb_agg(n.display_name order by lower(n.display_name),n.display_name) from (
    select distinct btrim(d.display_name) display_name
    from public.school_teacher_subjects t
    join public.school_memberships m on m.school_id=t.school_id and m.user_id=t.teacher_user_id and m.role='teacher' and m.active
    join public.school_staff_directory d on d.school_id=t.school_id and d.user_id=t.teacher_user_id
    where t.school_id=j.school_id and t.class_id=j.class_id and t.subject_id=j.subject_id
     and nullif(btrim(d.display_name),'') is not null and position('@' in d.display_name)=0
     and btrim(d.display_name) !~* '^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$'
   ) n),'[]'::jsonb) teacher_names
   from public.school_class_subjects j join public.school_subjects s on s.school_id=j.school_id and s.id=j.subject_id
   where j.school_id=p_school_id and j.class_id=own_class
  ), lesson_marks as (
   select schools_private.visible_register_status(p_school_id,l.id,pupil,l.begins_at,a.status,a.teacher_draft,p.published_at) status
   from public.school_lessons l
   left join schools_private.lesson_attendance_publications p on p.school_id=l.school_id and p.lesson_id=l.id
   left join schools_private.lesson_attendance a on a.school_id=l.school_id and a.lesson_id=l.id and a.student_id=pupil
   where l.school_id=p_school_id and l.class_id=own_class
    and l.begins_at>=(first_day::timestamp at time zone zone) and l.ends_at<=now_at
    and (case when p.published_at is not null then pupil=any(p.pupil_ids)
     else not moved or (l.begins_at at time zone zone)::date=local_day
      or a.student_id is not null or exists(select from schools_private.lesson_attendance_corrections x
        where x.school_id=l.school_id and x.lesson_id=l.id and x.student_id=pupil) end)
  )
  select jsonb_build_object('subjects',coalesce((select jsonb_agg(to_jsonb(s) order by lower(s.name),s.name) from subjects s),'[]'::jsonb),
   'attendance',(select jsonb_build_object('month_start',first_day,
    'present',count(*) filter(where status='present'),'absent',count(*) filter(where status='absent'),
    'late',count(*) filter(where status='late'),'excused',count(*) filter(where status='excused'),
    'unmarked',count(*) filter(where status is null or status not in ('present','absent','late','excused'))) from lesson_marks))
 );
end $$;
revoke all on function public.schools_my_class_details(uuid,uuid) from public,anon,authenticated,service_role;
grant execute on function public.schools_my_class_details(uuid,uuid) to authenticated;
notify pgrst,'reload schema';
commit;
