begin;

create function schools_private.save_class_details(p_school_id uuid,p_branch_id uuid,p_name text,p_class_id uuid)
returns uuid language plpgsql security definer set search_path='' as $$
declare saved uuid;
begin
 perform schools_private.require_staff(p_school_id,false);
 if p_name is null or char_length(btrim(p_name)) not between 1 and 100 or not exists(
  select from public.school_branches b where b.school_id=p_school_id and b.id=p_branch_id) then
  raise exception 'Enter a class name and choose its school branch' using errcode='22023';
 end if;
 if p_class_id is null then
  insert into public.school_classes(school_id,branch_id,name,academic_year)
  values(p_school_id,p_branch_id,btrim(p_name),schools_private.current_class_year(p_school_id)) returning id into saved;
 else
  update public.school_classes set branch_id=p_branch_id,name=btrim(p_name)
  where school_id=p_school_id and id=p_class_id returning id into saved;
  if saved is null then raise exception 'Class not found in this school' using errcode='22023';end if;
 end if;
 perform schools_private.log_write(p_school_id,case when p_class_id is null then 'class.create' else 'class.update' end,saved);
 return saved;
end $$;

create function public.schools_save_class_details(p_school_id uuid,p_branch_id uuid,p_name text,p_class_id uuid default null)
returns uuid language sql security invoker set search_path='' as $$
 select schools_private.save_class_details(p_school_id,p_branch_id,p_name,p_class_id)
$$;

-- A class shows the same active, published timetable data as the timetable
-- itself. Invoker rights preserve the existing lesson and class read policies.
create function public.schools_class_timetable_periods(p_school_id uuid,p_class_id uuid)
returns jsonb language sql stable security invoker set search_path='' as $$
 with view_scope as materialized (
  select c.id,c.branch_id,schools_private.planning_zone(p_school_id) as zone
  from public.school_classes c where c.school_id=p_school_id and c.id=p_class_id
 ), periods as (
  select l.id,l.subject_id,l.begins_at,l.ends_at,l.room,l.teacher_user_id,
   jsonb_build_object('name',s.name) school_subjects
  from view_scope c join public.school_lessons l on l.school_id=p_school_id and l.class_id=c.id and l.branch_id=c.branch_id
  join public.school_subjects s on s.school_id=l.school_id and s.id=l.subject_id
  where c.branch_id=any(schools_private.visible_rolling_branches(p_school_id,c.branch_id))
   and l.ends_at>=(date_trunc('day',statement_timestamp() at time zone c.zone) at time zone c.zone)
  order by l.begins_at,l.id limit 75
 )
 select coalesce(jsonb_agg(to_jsonb(p) order by p.begins_at,p.id),'[]'::jsonb) from periods p
$$;
revoke all on function schools_private.save_class_details(uuid,uuid,text,uuid),
 public.schools_save_class_details(uuid,uuid,text,uuid),public.schools_class_timetable_periods(uuid,uuid) from public,anon,authenticated;
grant execute on function schools_private.save_class_details(uuid,uuid,text,uuid),
 public.schools_save_class_details(uuid,uuid,text,uuid),public.schools_class_timetable_periods(uuid,uuid) to authenticated;
notify pgrst,'reload schema';
commit;
