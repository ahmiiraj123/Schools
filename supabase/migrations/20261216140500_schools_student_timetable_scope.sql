begin;
create or replace function schools_private.catalog_read(p_school uuid, p_class uuid default null, p_branch uuid default null)
returns boolean language sql stable security definer set search_path to '' as $$
  select schools_private.has_role(p_school, array_remove(enum_range(null::public.school_role),'student'::public.school_role))
  or (schools_private.has_role(p_school, array['student']::public.school_role[]) and exists (
    select 1 from public.school_students s
    join public.school_classes c on c.school_id=s.school_id and c.id=s.class_id
    where s.school_id=p_school and s.user_id=(select auth.uid())
      and (p_class is null or p_class=c.id) and (p_branch is null or p_branch=c.branch_id)
  ));
$$;
revoke all on function schools_private.catalog_read(uuid,uuid,uuid) from public, anon;
grant execute on function schools_private.catalog_read(uuid,uuid,uuid) to authenticated;

alter policy classes_read on public.school_classes using (schools_private.catalog_read(school_id,id,null));
alter policy branches_read on public.school_branches using (schools_private.catalog_read(school_id,null,id));

alter policy academic_read on public.school_subjects using (
  schools_private.has_role(school_id, array_remove(enum_range(null::public.school_role),'student'::public.school_role))
  or (schools_private.has_role(school_id,array['student']::public.school_role[]) and (
    exists(select 1 from public.school_lessons l where l.school_id=school_subjects.school_id and l.subject_id=school_subjects.id)
    or exists(select 1 from public.school_exams e where e.school_id=school_subjects.school_id and e.subject_id=school_subjects.id and e.published)
    or exists(select 1 from public.school_assignments a where a.school_id=school_subjects.school_id and a.subject_id=school_subjects.id and a.published)
  ))
);

create or replace function public.schools_my_timetable(p_school_id uuid)
returns jsonb language sql stable security invoker set search_path to '' as $$
  with own_classes as (
    select distinct s.school_id,s.class_id from public.school_students s
    where s.school_id=p_school_id and s.user_id=(select auth.uid())
      and schools_private.has_role(p_school_id,array['student']::public.school_role[])
  ),
  schedule as (
    select c.name as class_name, sub.name as subject, l.begins_at,l.ends_at,l.room
    from own_classes own
    join public.school_lessons l on l.school_id=own.school_id and l.class_id=own.class_id
    join public.school_classes c on c.school_id=l.school_id and c.id=l.class_id
    join public.school_subjects sub on sub.school_id=l.school_id and sub.id=l.subject_id
    where l.ends_at>now()
    order by l.begins_at,l.id limit 51
  )
  select jsonb_build_object(
    'time_zone',coalesce((select s.timezone from public.school_settings s where s.school_id=p_school_id and exists(select 1 from own_classes)), 'UTC'),
    'server_now',now(),
    'lessons',coalesce((select jsonb_agg(to_jsonb(schedule) order by begins_at, ends_at, subject, room) from schedule),'[]'::jsonb));
$$;
revoke all on function public.schools_my_timetable(uuid) from public,anon;
grant execute on function public.schools_my_timetable(uuid) to authenticated;
commit;
