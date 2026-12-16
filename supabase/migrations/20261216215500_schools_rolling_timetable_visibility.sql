begin;
create function schools_private.visible_rolling_branches(p_school_id uuid,p_branch_id uuid default null)
returns uuid[] language sql stable security definer set search_path='' as $$
 select coalesce(array_agg(r.branch_id order by r.branch_id),'{}'::uuid[])
 from public.school_rolling_timetables r
 where r.school_id=p_school_id and r.active and (p_branch_id is null or r.branch_id=p_branch_id)
 and schools_private.has_role(p_school_id)
 and (schools_private.has_role(p_school_id,array_remove(enum_range(null::public.school_role),'student'::public.school_role))
      or exists(select from public.school_students pupil join public.school_classes c on c.school_id=pupil.school_id and c.id=pupil.class_id
       where pupil.school_id=r.school_id and pupil.user_id=(select auth.uid()) and c.branch_id=r.branch_id))
$$;
revoke all on function schools_private.visible_rolling_branches(uuid,uuid) from public,anon,authenticated;
grant execute on function schools_private.visible_rolling_branches(uuid,uuid) to authenticated;

create or replace function public.schools_timetable_active_view(p_school_id uuid,p_branch_id uuid default null)
returns jsonb language plpgsql stable security invoker set search_path to '' as $$
declare zone text; local_today date; month_start date; next_month date; is_pupil boolean; slots jsonb; visible uuid[];
begin
 if not coalesce(schools_private.has_role(p_school_id),false) then raise exception 'School timetable access required' using errcode='42501'; end if;
 zone:=schools_private.planning_zone(p_school_id);
 visible:=schools_private.visible_rolling_branches(p_school_id,p_branch_id);
 local_today:=(statement_timestamp() at time zone zone)::date;
 month_start:=date_trunc('month',local_today::timestamp)::date;
 next_month:=(month_start+interval '1 month')::date;
 is_pupil:=schools_private.has_role(p_school_id,array['student']::public.school_role[]) and not schools_private.has_role(p_school_id,array_remove(enum_range(null::public.school_role),'student'::public.school_role));
 slots:=coalesce((
   select jsonb_agg(to_jsonb(q) order by q.begins_at,q.class_id,q.subject_name)
   from (
    select l.class_id,c.name class_name,b.name branch_name,s.name subject_name,coalesce(d.display_name,'') teacher_name,l.room,l.begins_at,l.ends_at
    from public.school_lessons l join public.school_classes c on c.school_id=l.school_id and c.id=l.class_id
    join public.school_branches b on b.school_id=c.school_id and b.id=c.branch_id
    join public.school_subjects s on s.school_id=l.school_id and s.id=l.subject_id
    left join public.school_staff_directory d on d.school_id=l.school_id and d.user_id=l.teacher_user_id
    where l.school_id=p_school_id and l.branch_id=any(visible)
     and l.ends_at>statement_timestamp() and l.begins_at<(next_month::timestamp at time zone zone)
     and (not is_pupil or exists(select from public.school_students st where st.school_id=l.school_id and st.class_id=l.class_id and st.user_id=(select auth.uid())))
    order by l.begins_at,l.id limit 6501
   ) q),'[]'::jsonb);
 return jsonb_build_object('from',month_start,'through',next_month-1,
  'time_zone',zone,'rolling_active',cardinality(visible)>0,'slots',slots,'truncated',jsonb_array_length(slots)=6501);
end $$;
create or replace function public.schools_my_timetable(p_school_id uuid)
returns jsonb language sql stable security invoker set search_path to '' as $$
  with own_classes as (
    select distinct s.school_id,s.class_id from public.school_students s
    where s.school_id=p_school_id and s.user_id=(select auth.uid())
      and schools_private.has_role(p_school_id,array['student']::public.school_role[])
  ),
  running as materialized (select schools_private.visible_rolling_branches(p_school_id,null) as ids),
  schedule as (
    select c.name as class_name, sub.name as subject, l.begins_at,l.ends_at,l.room
    from own_classes own
    join public.school_lessons l on l.school_id=own.school_id and l.class_id=own.class_id
    join public.school_classes c on c.school_id=l.school_id and c.id=l.class_id
    join public.school_subjects sub on sub.school_id=l.school_id and sub.id=l.subject_id
    cross join running r
    where c.branch_id=any(r.ids) and l.ends_at>now()
    order by l.begins_at,l.id limit 51
  )
  select jsonb_build_object(
    'time_zone',coalesce((select s.timezone from public.school_settings s where s.school_id=p_school_id and exists(select 1 from own_classes)), 'UTC'),
    'server_now',now(),
    'rolling_active',exists(select from own_classes own join public.school_classes c on c.school_id=own.school_id and c.id=own.class_id cross join running r where c.branch_id=any(r.ids)),
    'lessons',coalesce((select jsonb_agg(to_jsonb(schedule) order by begins_at, ends_at, subject, room) from schedule),'[]'::jsonb));
$$;
create or replace function schools_private.rolling_timetable_control(p_school_id uuid,p_branch_id uuid,p_stop boolean default false)
returns jsonb language plpgsql security definer set search_path to '' as $$
declare row public.school_rolling_timetables%rowtype;
begin
 if not schools_private.planner_allowed(p_school_id) or not exists(select from public.school_branches where school_id=p_school_id and id=p_branch_id) then raise exception 'Branch timetable unavailable' using errcode='42501';end if;
 if p_stop then
  perform pg_advisory_xact_lock(hashtextextended(p_school_id::text,8141));
  update public.school_rolling_timetables set active=false,last_note='Stopped; the timetable is hidden. Previously published periods and attendance were kept.' where school_id=p_school_id and branch_id=p_branch_id and active;
 end if;
 select * into row from public.school_rolling_timetables where school_id=p_school_id and branch_id=p_branch_id;
 return jsonb_build_object('active',coalesce(row.active,false),'next_month',row.next_month,'last_month',row.last_month,
  'last_added',row.last_added,'last_skipped',row.last_skipped,'last_note',row.last_note,'checked_at',row.checked_at);
end $$;

-- Retire manual timetable deletion, including calls made by already-open tabs.
revoke execute on function public.schools_remove_timetable_periods(uuid,uuid,date,integer,text) from public,anon,authenticated;
revoke execute on function schools_private.remove_timetable_periods(uuid,uuid,date,integer,text) from public,anon,authenticated;
commit;
