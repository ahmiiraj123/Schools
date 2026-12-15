begin;
create function schools_private.timetable_teacher_assigned(t uuid,c uuid,teacher uuid)
returns boolean language sql stable security definer set search_path='' as $$
 select schools_private.academic_lead(t)
 and exists (select 1 from schools_private.teacher_classes tc join public.school_memberships m on m.school_id=tc.school_id and m.user_id=tc.teacher_user_id and m.role='teacher' and m.active
 where tc.school_id=t and tc.class_id=c and tc.teacher_user_id=teacher)
$$;
revoke all on function schools_private.timetable_teacher_assigned(uuid,uuid,uuid) from public,anon,authenticated;
grant execute on function schools_private.timetable_teacher_assigned(uuid,uuid,uuid) to authenticated;
create function public.schools_draft_timetable(p_school_id uuid,p_class_id uuid,p_subject_id uuid,p_teacher_id uuid,p_room text,p_from date,p_to date,p_weekdays integer[],p_day_start time,p_day_end time,p_minutes integer,p_count integer)
returns table(begins_at timestamptz,ends_at timestamptz)
language plpgsql stable security invoker set search_path='' as $$
begin
 if not schools_private.academic_lead(p_school_id) then raise exception 'Permission denied' using errcode='42501'; end if;
 if p_from is null or p_to is null or p_to<p_from or p_to-p_from>62 or p_room is null or length(trim(p_room)) not between 1 and 80 or
 p_weekdays is null or cardinality(p_weekdays) not between 1 and 7 or exists(select 1 from unnest(p_weekdays) d where d is null or d not between 1 and 7)
 or p_day_start is null or p_day_end is null or p_day_end<=p_day_start or p_minutes not between 15 and 180 or p_minutes is null or p_count is null or p_count not between 1 and 40
 or extract(epoch from p_day_end-p_day_start)<p_minutes*60
 then raise exception 'Invalid planning range' using errcode='22023'; end if;
 if not schools_private.timetable_teacher_assigned(p_school_id,p_class_id,p_teacher_id)
 or not exists(select from public.school_subjects s where s.school_id=p_school_id and s.id=p_subject_id)
 then raise exception 'Select a subject and an assigned teacher in this school' using errcode='22023'; end if;
 return query
 select chosen.start_at,chosen.start_at+make_interval(mins=>p_minutes)
 from generate_series(0,p_to-p_from) as dates(day_offset)
 cross join lateral (
  select candidate.start_at
  from generate_series(((p_from+dates.day_offset)+p_day_start) at time zone 'UTC',
   (((p_from+dates.day_offset)+p_day_end) at time zone 'UTC')-make_interval(mins=>p_minutes),interval '15 minutes') candidate(start_at)
  where not exists(select from public.school_lessons l where l.school_id=p_school_id
   and (l.class_id=p_class_id or l.teacher_user_id=p_teacher_id or l.room=lower(trim(p_room)))
   and tstzrange(l.begins_at,l.ends_at,'[)') && tstzrange(candidate.start_at,candidate.start_at+make_interval(mins=>p_minutes),'[)'))
  order by candidate.start_at limit 1
 ) chosen
 where extract(isodow from (p_from+dates.day_offset))::integer=any(p_weekdays)
 order by chosen.start_at limit p_count;
end $$;
create function public.schools_save_timetable_batch(p_school_id uuid,p_class_id uuid,p_subject_id uuid,p_teacher_id uuid,p_room text,p_minutes integer,p_starts timestamptz[])
returns integer language plpgsql security invoker set search_path='' as $$
declare saved integer;
begin
 if not schools_private.academic_lead(p_school_id) then raise exception 'Permission denied' using errcode='42501'; end if;
 if p_starts is null or cardinality(p_starts) not between 1 and 40 or p_minutes is null or p_minutes not between 15 and 180
 or p_room is null or length(trim(p_room)) not between 1 and 80
 or exists(select from unnest(p_starts) s where s is null or not isfinite(s))
 then raise exception 'Invalid confirmed draft' using errcode='22023'; end if;
 if not schools_private.timetable_teacher_assigned(p_school_id,p_class_id,p_teacher_id) then raise exception 'Teacher is not assigned' using errcode='22023'; end if;
 insert into public.school_lessons(school_id,class_id,subject_id,teacher_user_id,begins_at,ends_at,room)
 select p_school_id,p_class_id,p_subject_id,p_teacher_id,s,s+make_interval(mins=>p_minutes),lower(trim(p_room))
 from unnest(p_starts) s order by s;
 get diagnostics saved=row_count;
 return saved;
end $$;
revoke all on function public.schools_draft_timetable(uuid,uuid,uuid,uuid,text,date,date,integer[],time,time,integer,integer),public.schools_save_timetable_batch(uuid,uuid,uuid,uuid,text,integer,timestamptz[]) from public,anon,authenticated;
grant execute on function public.schools_draft_timetable(uuid,uuid,uuid,uuid,text,date,date,integer[],time,time,integer,integer),public.schools_save_timetable_batch(uuid,uuid,uuid,uuid,text,integer,timestamptz[]) to authenticated;
commit;
