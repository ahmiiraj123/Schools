begin;
create function public.schools_timetable_active_view(p_school_id uuid,p_branch_id uuid default null)
returns jsonb language plpgsql stable security invoker set search_path to '' as $$
declare zone text; local_today date; month_start date; next_month date; is_pupil boolean; slots jsonb;
begin
 if not coalesce(schools_private.has_role(p_school_id),false) then raise exception 'School timetable access required' using errcode='42501'; end if;
 zone:=schools_private.planning_zone(p_school_id);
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
    where l.school_id=p_school_id and (p_branch_id is null or l.branch_id=p_branch_id)
     and l.ends_at>statement_timestamp() and l.begins_at<(next_month::timestamp at time zone zone)
     and (not is_pupil or exists(select from public.school_students st where st.school_id=l.school_id and st.class_id=l.class_id and st.user_id=(select auth.uid())))
    order by l.begins_at,l.id limit 6501
   ) q),'[]'::jsonb);
 return jsonb_build_object('from',month_start,'through',next_month-1,
  'time_zone',zone,'slots',slots,'truncated',jsonb_array_length(slots)=6501);
end $$;
revoke all on function public.schools_timetable_active_view(uuid,uuid) from public,anon;
grant execute on function public.schools_timetable_active_view(uuid,uuid) to authenticated;

create or replace function public.schools_timetable_draft_checkout(p_school_id uuid,p_branch_id uuid,p_action text,p_revision integer default null,p_input jsonb default '{}'::jsonb)
returns jsonb language plpgsql security invoker set search_path to '' as $$
declare existing jsonb;
begin
 if p_action='generate' and (p_input->>'mode') is distinct from 'rolling' then
  raise exception 'Only Rolling Monthly timetables are available.' using errcode='22023';
 end if;
 if p_action in ('save','publish') then
  existing:=schools_private.timetable_draft_checkout(p_school_id,p_branch_id,'read',null,'{}'::jsonb);
  if (existing->>'mode') is distinct from 'rolling' then
   raise exception 'Replace the old draft with a Rolling Monthly draft.' using errcode='22023';
  end if;
 end if;
 return schools_private.timetable_draft_checkout(p_school_id,p_branch_id,p_action,p_revision,p_input);
end $$;

create or replace function public.schools_preview_timetable_period(p_school_id uuid,p_branch_id uuid,p_mode text,p_start date)
returns jsonb language plpgsql security invoker set search_path to '' as $$
begin
 if p_mode is distinct from 'rolling' then raise exception 'Only Rolling Monthly timetables are available.' using errcode='22023';end if;
 return schools_private.preview_timetable_period(p_school_id,p_branch_id,p_mode,p_start);
end $$;
create or replace function public.schools_publish_timetable_period(p_school_id uuid,p_branch_id uuid,p_mode text,p_start date,p_reviewed jsonb)
returns integer language plpgsql security invoker set search_path to '' as $$
begin
 if p_mode is distinct from 'rolling' then raise exception 'Only Rolling Monthly timetables are available.' using errcode='22023';end if;
 return schools_private.publish_timetable_period(p_school_id,p_branch_id,p_mode,p_start,p_reviewed);
end $$;
commit;
