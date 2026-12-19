begin;
-- Student and Guardian requests share dates, locking, overlap rules and the approval queue.
create function schools_private.insert_student_leave_range(p_school_id uuid,pupil uuid,caller uuid,p_day date,p_ends_on date,p_from_time time,p_reason text)
returns jsonb language plpgsql security invoker set search_path='' as $$
declare zone text; today date; id_out uuid; start_time timestamptz; end_time timestamptz;
begin
 zone:=schools_private.planning_zone(p_school_id);today:=(statement_timestamp() at time zone zone)::date;
 if p_day is null or p_ends_on is null or not isfinite(p_day) or not isfinite(p_ends_on) or p_day<today or p_ends_on<p_day
  or p_ends_on>date '9999-12-30' or length(coalesce(btrim(p_reason),''))>500
  or (p_day=today and (p_from_time is null or p_from_time>=time '24:00')) or (p_day>today and p_from_time is not null) then
  raise exception 'Choose valid school-local leave dates and a start time if the leave begins today.' using errcode='22023';end if;
 start_time:=(p_day+coalesce(p_from_time,time '00:00')) at time zone zone;
 end_time:=(p_ends_on+1)::timestamp at time zone zone;
 if (start_time at time zone zone)<>(p_day+coalesce(p_from_time,time '00:00')) or end_time<=start_time then
  raise exception 'This local time is not available; choose another time.' using errcode='22023';end if;
 -- Same per-pupil transaction lock as leave approval and attendance publishing.
 perform schools_private.student_leave_lock(p_school_id,pupil);
 if exists(select from schools_private.student_leave a where a.school_id=p_school_id and a.student_id=pupil
   and a.status in ('pending','approved') and a.leave_day<=p_ends_on and coalesce(a.ends_on,a.leave_day)>=p_day) then
  raise exception 'A pending or approved leave request overlaps these dates.' using errcode='23505';end if;
 insert into schools_private.student_leave(school_id,student_id,requested_by,leave_day,ends_on,from_time,starts_at,ends_at,reason)
 values(p_school_id,pupil,caller,p_day,p_ends_on,p_from_time,start_time,end_time,coalesce(btrim(p_reason),''))
 returning id into id_out;
 return jsonb_build_object('id',id_out,'status','pending','leave_day',p_day,'ends_on',p_ends_on);
end $$;

create or replace function schools_private.request_student_leave_range(p_school_id uuid,p_day date,p_ends_on date,p_from_time time,p_reason text)
returns jsonb language plpgsql security definer set search_path='' as $$
declare caller uuid:=auth.uid(); pupil uuid;
begin
 if caller is null or not coalesce(schools_private.has_role(p_school_id,array['student']::public.school_role[]),false) then
  raise exception 'A linked student account is required' using errcode='42501';end if;
 select id into pupil from public.school_students where school_id=p_school_id and user_id=caller for share;
 if not found then raise exception 'A linked student account is required' using errcode='42501';end if;
 return schools_private.insert_student_leave_range(p_school_id,pupil,caller,p_day,p_ends_on,p_from_time,p_reason);
end $$;
revoke all on function schools_private.insert_student_leave_range(uuid,uuid,uuid,date,date,time,text) from public,anon,authenticated,service_role;

create function public.schools_guardian_leave_workspace(p_school_id uuid,p_student_id uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare zone text;
begin
 if not exists(select from schools_private.guardian_attendance_children(p_school_id) c where c.child_id=p_student_id) then
  raise exception 'Linked child leave is not available' using errcode='42501';end if;
 zone:=schools_private.planning_zone(p_school_id);
 return jsonb_build_object('today',(statement_timestamp() at time zone zone)::date,'time_zone',zone,'requests',coalesce((
  select jsonb_agg(to_jsonb(q)-'priority' order by q.priority,q.created_at desc,q.id) from (
   select a.id,a.leave_day,coalesce(a.ends_on,a.leave_day) ends_on,a.from_time,a.status,a.created_at,
    case when a.status='pending' then 0 else 1 end priority
   from schools_private.student_leave a
   where a.school_id=p_school_id and a.student_id=p_student_id
   order by priority,a.created_at desc,a.id limit 200
  ) q
 ),'[]'::jsonb));
end $$;

create function public.schools_request_guardian_leave_range(
 p_school_id uuid,p_student_id uuid,p_day date,p_ends_on date,p_from_time time,p_reason text
) returns jsonb language plpgsql security definer set search_path='' as $$
declare actor uuid:=auth.uid(); pupil uuid;
begin
 if actor is null or not coalesce(schools_private.has_role(p_school_id,array['parent']::public.school_role[]),false) then
  raise exception 'Linked child leave is not available' using errcode='42501';end if;
 -- Stabilize the active membership and this exact verified link alongside the
 -- existing student's per-pupil request/review lock.
 perform 1 from public.school_memberships m where m.school_id=p_school_id and m.user_id=actor and m.role='parent' and m.active for share;
 if not found then raise exception 'Linked child leave is not available' using errcode='42501';end if;
 select s.id into pupil from public.school_students s
 join schools_private.guardians g on g.school_id=s.school_id and g.student_id=s.id
 where s.school_id=p_school_id and s.id=p_student_id and g.guardian_user_id=actor
   and g.verified_at<=statement_timestamp()
 for share of s,g;
 if not found then raise exception 'Linked child leave is not available' using errcode='42501';end if;
 return schools_private.insert_student_leave_range(p_school_id,pupil,actor,p_day,p_ends_on,p_from_time,p_reason);
end $$;

revoke all on function public.schools_guardian_leave_workspace(uuid,uuid),
 public.schools_request_guardian_leave_range(uuid,uuid,date,date,time,text) from public,anon,authenticated,service_role;
grant execute on function public.schools_guardian_leave_workspace(uuid,uuid),
 public.schools_request_guardian_leave_range(uuid,uuid,date,date,time,text) to authenticated;
notify pgrst,'reload schema';
commit;
