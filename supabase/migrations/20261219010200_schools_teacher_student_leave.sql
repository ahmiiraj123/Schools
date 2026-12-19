begin;

-- Existing RPC entry points, ACLs, date ranges and attendance effects remain unchanged.
create or replace function schools_private.student_leave_workspace(p_school_id uuid,p_branch_id uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare may_review boolean:=coalesce(schools_private.has_role(p_school_id,array['owner','administrator']::public.school_role[]),false);
 teacher_review boolean:=coalesce(schools_private.teacher_action_allowed(p_school_id,'student_leave_decide'),false);
 pupil uuid; zone text; today date;
begin
 if schools_private.has_role(p_school_id,array['student']::public.school_role[]) then
  select id into pupil from public.school_students where school_id=p_school_id and user_id=auth.uid();
 end if;
 if not may_review and not teacher_review and pupil is null then raise exception 'Student leave access required' using errcode='42501';end if;
 if p_branch_id is not null and not exists(select from public.school_branches b where b.school_id=p_school_id and b.id=p_branch_id) then
  raise exception 'Invalid branch' using errcode='22023';end if;
 zone:=schools_private.planning_zone(p_school_id);today:=(statement_timestamp() at time zone zone)::date;
 return jsonb_build_object('today',today,'time_zone',zone,'can_request',pupil is not null,'can_review',may_review or teacher_review,'requests',coalesce((
  select jsonb_agg(to_jsonb(q) order by q.priority,q.created_at desc,q.id) from (
   select a.id,s.display_name student_name,a.leave_day,coalesce(a.ends_on,a.leave_day) ends_on,a.from_time,a.status,a.reason,a.created_at,
     case when a.status='pending' then 0 else 1 end priority,
     c.branch_id,b.name branch_name,s.id student_id
   from schools_private.student_leave a
   join public.school_students s on s.school_id=a.school_id and s.id=a.student_id
   join public.school_classes c on c.school_id=s.school_id and c.id=s.class_id
   join public.school_branches b on b.school_id=c.school_id and b.id=c.branch_id
   where a.school_id=p_school_id and (p_branch_id is null or c.branch_id=p_branch_id)
    and (may_review or a.student_id=pupil
     or (teacher_review and a.status='pending' and exists(
      select from public.school_teacher_subjects t where t.school_id=c.school_id
       and t.class_id=c.id and t.teacher_user_id=(select auth.uid())
     )))
   order by priority,a.created_at desc,a.id limit 200
  ) q
 ),'[]'::jsonb));
end $$;

create or replace function schools_private.review_student_leave(p_school_id uuid,p_request_id uuid,p_decision text)
returns jsonb language plpgsql security definer set search_path='' as $$
declare pupil uuid; pupil_class uuid;
 staff boolean:=coalesce(schools_private.has_role(p_school_id,array['owner','administrator']::public.school_role[]),false);
begin
 if not staff and not coalesce(schools_private.lock_teacher_action_allowed(p_school_id,'student_leave_decide'),false) then
  raise exception 'Student leave decision not authorized' using errcode='42501';end if;
 if p_decision is null or p_decision not in ('approved','rejected') then raise exception 'Choose approve or reject' using errcode='22023';end if;
 if staff then
  select student_id into pupil from schools_private.student_leave where school_id=p_school_id and id=p_request_id;
  if not found then raise exception 'Leave request unavailable' using errcode='42501';end if;
 else
  -- The entitlement lock is acquired before examining the pupil or canonical class assignment.
  -- Hold the pupil and one current link against reassignment/unlinking for this decision.
  select s.id,s.class_id into pupil,pupil_class
  from schools_private.student_leave a join public.school_students s
   on s.school_id=a.school_id and s.id=a.student_id
  where a.school_id=p_school_id and a.id=p_request_id and a.status='pending'
  for share of s;
  if not found then raise exception 'Leave request unavailable' using errcode='42501';end if;
  perform 1 from public.school_teacher_subjects t where t.school_id=p_school_id
   and t.class_id=pupil_class and t.teacher_user_id=auth.uid() limit 1 for share of t;
  if not found then raise exception 'Leave request unavailable' using errcode='42501';end if;
 end if;
 perform schools_private.student_leave_lock(p_school_id,pupil);
 update schools_private.student_leave set status=p_decision,reviewed_at=clock_timestamp(),reviewed_by=auth.uid()
 where school_id=p_school_id and id=p_request_id and status='pending';
 if not found then raise exception 'This leave request was already reviewed. Refresh and try again.' using errcode='40001';end if;
 perform schools_private.log_write(p_school_id,'student_leave.'||p_decision,p_request_id);
 return jsonb_build_object('id',p_request_id,'status',p_decision);
end $$;

commit;
