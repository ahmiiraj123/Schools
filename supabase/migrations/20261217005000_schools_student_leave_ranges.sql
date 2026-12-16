begin;

alter table schools_private.student_leave
 add column ends_on date check(ends_on is null or (isfinite(ends_on) and ends_on>=leave_day));

create or replace function schools_private.student_leave_workspace(p_school_id uuid,p_branch_id uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare may_review boolean:=coalesce(schools_private.has_role(p_school_id,array['owner','administrator']::public.school_role[]),false);
 pupil uuid; zone text; today date;
begin
 if schools_private.has_role(p_school_id,array['student']::public.school_role[]) then
  select id into pupil from public.school_students where school_id=p_school_id and user_id=auth.uid();
 end if;
 if not may_review and pupil is null then raise exception 'Student leave access required' using errcode='42501';end if;
 if p_branch_id is not null and not exists(select from public.school_branches b where b.school_id=p_school_id and b.id=p_branch_id) then
  raise exception 'Invalid branch' using errcode='22023';end if;
 zone:=schools_private.planning_zone(p_school_id);today:=(statement_timestamp() at time zone zone)::date;
 return jsonb_build_object('today',today,'time_zone',zone,'can_request',pupil is not null,'can_review',may_review,'requests',coalesce((
  select jsonb_agg(to_jsonb(q) order by q.priority,q.created_at desc,q.id) from (
   select a.id,s.display_name student_name,a.leave_day,coalesce(a.ends_on,a.leave_day) ends_on,a.from_time,a.status,a.reason,a.created_at,
     case when a.status='pending' then 0 else 1 end priority,
     c.branch_id,b.name branch_name,s.id student_id
   from schools_private.student_leave a
   join public.school_students s on s.school_id=a.school_id and s.id=a.student_id
   join public.school_classes c on c.school_id=s.school_id and c.id=s.class_id
   join public.school_branches b on b.school_id=c.school_id and b.id=c.branch_id
   where a.school_id=p_school_id and (p_branch_id is null or c.branch_id=p_branch_id)
    and (may_review or a.student_id=pupil)
   order by priority,a.created_at desc,a.id limit 200
  ) q
 ),'[]'::jsonb));
end $$;

create function schools_private.request_student_leave_range(p_school_id uuid,p_day date,p_ends_on date,p_from_time time,p_reason text)
returns jsonb language plpgsql security definer set search_path='' as $$
declare caller uuid:=auth.uid(); pupil uuid; zone text; today date; id_out uuid; start_time timestamptz; end_time timestamptz;
begin
 if caller is null or not coalesce(schools_private.has_role(p_school_id,array['student']::public.school_role[]),false) then
  raise exception 'A linked student account is required' using errcode='42501';end if;
 select id into pupil from public.school_students where school_id=p_school_id and user_id=caller for share;
 if not found then raise exception 'A linked student account is required' using errcode='42501';end if;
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

-- The existing API still accepts single dates and uses the same overlap guard.
create or replace function schools_private.request_student_leave(p_school_id uuid,p_day date,p_from_time time,p_reason text)
returns jsonb language sql security definer set search_path='' as $$
 select schools_private.request_student_leave_range(p_school_id,p_day,p_day,p_from_time,p_reason)
$$;
create function public.schools_request_student_leave_range(p_school_id uuid,p_day date,p_ends_on date,p_from_time time,p_reason text)
returns jsonb language sql security invoker set search_path='' as $$
 select schools_private.request_student_leave_range(p_school_id,p_day,p_ends_on,p_from_time,p_reason)
$$;
revoke all on function public.schools_request_student_leave_range(uuid,date,date,time,text),
 schools_private.request_student_leave_range(uuid,date,date,time,text) from public,anon,authenticated;
grant execute on function public.schools_request_student_leave_range(uuid,date,date,time,text),
 schools_private.request_student_leave_range(uuid,date,date,time,text) to authenticated;
notify pgrst,'reload schema';
commit;
