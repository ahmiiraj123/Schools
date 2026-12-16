begin;

create table schools_private.student_leave(
 id uuid primary key default gen_random_uuid(),school_id uuid not null,student_id uuid not null,
 requested_by uuid references auth.users(id) on delete set null,leave_day date not null,from_time time,
 starts_at timestamptz not null,ends_at timestamptz not null,
 reason text not null default '' check(length(reason)<=500),
 status text not null default 'pending' check(status in ('pending','approved','rejected')),
 created_at timestamptz not null default clock_timestamp(),
 reviewed_at timestamptz,reviewed_by uuid references auth.users(id) on delete set null,
 foreign key(school_id,student_id) references public.school_students(school_id,id) on delete cascade,
 check(ends_at>starts_at)
);
create unique index student_leave_one_open_day on schools_private.student_leave(school_id,student_id,leave_day) where status in ('pending','approved');
create index student_leave_approved_period on schools_private.student_leave(school_id,student_id,starts_at,ends_at) where status='approved';
create index student_leave_review_by_school on schools_private.student_leave(school_id,status,created_at desc);
alter table schools_private.student_leave enable row level security;
revoke all on schools_private.student_leave from public,anon,authenticated;

create function schools_private.student_leave_covers(t uuid,pupil uuid,begins timestamptz)
returns boolean language sql stable set search_path='' as $$
 select exists(select from schools_private.student_leave a where a.school_id=t and a.student_id=pupil
  and a.status='approved' and a.starts_at<=begins and begins<a.ends_at)
$$;
create function schools_private.student_leave_lock(t uuid,pupil uuid)
returns void language sql volatile set search_path='' as $$
 select pg_advisory_xact_lock(hashtextextended('student_leave:'||t::text||':'||pupil::text,6241))
$$;
create function schools_private.leave_adjusted_status(mark text,covered boolean)
returns text language sql immutable set search_path='' as $$
 select case when covered and mark is distinct from 'present' and mark is distinct from 'late' then 'excused' else mark end
$$;
revoke all on function schools_private.student_leave_covers(uuid,uuid,timestamptz),schools_private.student_leave_lock(uuid,uuid),
 schools_private.leave_adjusted_status(text,boolean) from public,anon,authenticated;

-- Coordinate actual marks and approval under one transaction lock. The private
-- table remains closed to direct client DML; a trigger also guards future write paths.
create function schools_private.protect_leave_attendance()
returns trigger language plpgsql security definer set search_path='' as $$
declare t uuid; pupil uuid; lesson uuid; starts timestamptz;
begin
 t:=new.school_id;pupil:=new.student_id;lesson:=new.lesson_id;
 if tg_op='UPDATE' and (new.school_id,new.student_id,new.lesson_id) is distinct from (old.school_id,old.student_id,old.lesson_id) then
  raise exception 'Attendance record scope cannot change' using errcode='22023';end if;
 perform schools_private.student_leave_lock(t,pupil);
 select begins_at into starts from public.school_lessons where school_id=t and id=lesson;
 if schools_private.student_leave_covers(t,pupil,starts) then
  raise exception 'This period is locked because student leave was approved.' using errcode='P0018';end if;
 return new;
end $$;
revoke all on function schools_private.protect_leave_attendance() from public,anon,authenticated;
create trigger protect_approved_leave_attendance before insert or update on schools_private.lesson_attendance
 for each row execute function schools_private.protect_leave_attendance();

create function schools_private.student_leave_workspace(p_school_id uuid,p_branch_id uuid)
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
   select a.id,s.display_name student_name,a.leave_day,a.from_time,a.status,a.reason,a.created_at,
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

create function schools_private.request_student_leave(p_school_id uuid,p_day date,p_from_time time,p_reason text)
returns jsonb language plpgsql security definer set search_path='' as $$
declare caller uuid:=auth.uid(); pupil uuid; zone text; today date; id_out uuid; start_time timestamptz;
begin
 if caller is null or not coalesce(schools_private.has_role(p_school_id,array['student']::public.school_role[]),false) then
  raise exception 'A linked student account is required' using errcode='42501';end if;
 select id into pupil from public.school_students where school_id=p_school_id and user_id=caller for share;
 if not found then raise exception 'A linked student account is required' using errcode='42501';end if;
 zone:=schools_private.planning_zone(p_school_id);today:=(statement_timestamp() at time zone zone)::date;
 if p_day is null or not isfinite(p_day) or p_day<today or p_day>date '9999-12-30' or length(coalesce(btrim(p_reason),''))>500
  or (p_day=today and (p_from_time is null or p_from_time>=time '24:00')) or (p_day>today and p_from_time is not null) then
  raise exception 'Choose a school-local time for today or a future date. An optional reason may be up to 500 characters.' using errcode='22023';end if;
 start_time:=(p_day+coalesce(p_from_time,time '00:00')) at time zone zone;
 if (start_time at time zone zone)<>(p_day+coalesce(p_from_time,time '00:00')) then
  raise exception 'This local time is not available; choose another time.' using errcode='22023';end if;
 insert into schools_private.student_leave(school_id,student_id,requested_by,leave_day,from_time,starts_at,ends_at,reason)
 values(p_school_id,pupil,caller,p_day,p_from_time,start_time,(p_day+1)::timestamp at time zone zone,coalesce(btrim(p_reason),''))
 on conflict(school_id,student_id,leave_day) where status in ('pending','approved') do nothing returning id into id_out;
 if id_out is null then raise exception 'A pending or approved leave request already exists for that date.' using errcode='23505';end if;
 return jsonb_build_object('id',id_out,'status','pending');
end $$;

create function schools_private.review_student_leave(p_school_id uuid,p_request_id uuid,p_decision text)
returns jsonb language plpgsql security definer set search_path='' as $$
declare pupil uuid;
begin
 if not coalesce(schools_private.has_role(p_school_id,array['owner','administrator']::public.school_role[]),false) then
  raise exception 'School administrator authorization required' using errcode='42501';end if;
 if p_decision is null or p_decision not in ('approved','rejected') then raise exception 'Choose approve or reject' using errcode='22023';end if;
 select student_id into pupil from schools_private.student_leave where school_id=p_school_id and id=p_request_id;
 if not found then raise exception 'Leave request unavailable' using errcode='42501';end if;
 perform schools_private.student_leave_lock(p_school_id,pupil);
 update schools_private.student_leave set status=p_decision,reviewed_at=clock_timestamp(),reviewed_by=auth.uid()
 where school_id=p_school_id and id=p_request_id and status='pending';
 if not found then raise exception 'This leave request was already reviewed. Refresh and try again.' using errcode='40001';end if;
 perform schools_private.log_write(p_school_id,'student_leave.'||p_decision,p_request_id);
 return jsonb_build_object('id',p_request_id,'status',p_decision);
end $$;

revoke all on function schools_private.student_leave_workspace(uuid,uuid),schools_private.request_student_leave(uuid,date,time,text),
 schools_private.review_student_leave(uuid,uuid,text) from public,anon,authenticated;
grant execute on function schools_private.student_leave_workspace(uuid,uuid),schools_private.request_student_leave(uuid,date,time,text),
 schools_private.review_student_leave(uuid,uuid,text) to authenticated;
create function public.schools_student_leave_workspace(p_school_id uuid,p_branch_id uuid default null)
returns jsonb language sql stable security invoker set search_path='' as $$
 select schools_private.student_leave_workspace(p_school_id,p_branch_id)
$$;
create function public.schools_request_student_leave(p_school_id uuid,p_day date,p_from_time time,p_reason text)
returns jsonb language sql security invoker set search_path='' as $$
 select schools_private.request_student_leave(p_school_id,p_day,p_from_time,p_reason)
$$;
create function public.schools_review_student_leave(p_school_id uuid,p_request_id uuid,p_decision text)
returns jsonb language sql security invoker set search_path='' as $$
 select schools_private.review_student_leave(p_school_id,p_request_id,p_decision)
$$;
revoke all on function public.schools_student_leave_workspace(uuid,uuid),public.schools_request_student_leave(uuid,date,time,text),
 public.schools_review_student_leave(uuid,uuid,text) from public,anon,authenticated;
grant execute on function public.schools_student_leave_workspace(uuid,uuid),public.schools_request_student_leave(uuid,date,time,text),
 public.schools_review_student_leave(uuid,uuid,text) to authenticated;

-- Use the same effective status for the mark roster and classroom/family totals.
create or replace function schools_private.attendance_lesson_workspace(p_school_id uuid,p_lesson_id uuid,p_status text,p_limit integer,p_offset integer)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare lesson public.school_lessons%rowtype;
begin
 if coalesce(p_limit,0) not between 1 and 100 or coalesce(p_offset,-1) not between 0 and 1000000
  or (p_status is not null and p_status not in ('present','absent','late','excused','unmarked')) then
  raise exception 'Invalid attendance roster filter or page' using errcode='22023';end if;
 select * into lesson from public.school_lessons where school_id=p_school_id and id=p_lesson_id;
 if not found or not coalesce(schools_private.attendance_is_staff(p_school_id)
   or schools_private.attendance_owns_subject_lesson(p_school_id,lesson.class_id,lesson.teacher_user_id,lesson.subject_id),false) then
  raise exception 'Lesson attendance not authorized' using errcode='42501';end if;
 return (
  with pupil_marks as materialized (
   select s.id student_id,s.display_name,s.student_number,coalesce(schools_private.leave_adjusted_status(a.status,schools_private.student_leave_covers(s.school_id,s.id,lesson.begins_at)),'unmarked') status,
    schools_private.student_leave_covers(s.school_id,s.id,lesson.begins_at) leave_locked
   from public.school_students s left join schools_private.lesson_attendance a
    on a.school_id=s.school_id and a.lesson_id=p_lesson_id and a.student_id=s.id
   where s.school_id=p_school_id and s.class_id=lesson.class_id
  ), page as materialized (
   select student_id,display_name,student_number,status,leave_locked from pupil_marks
   where p_status is null or status=p_status
   order by lower(display_name),student_id limit (p_limit+1) offset p_offset
  )
  select jsonb_build_object(
   'summary',(select schools_private.attendance_count_summary(count(*),
    count(*) filter(where status='present'),count(*) filter(where status='absent'),count(*) filter(where status='late'),
    count(*) filter(where status='excused'),count(*) filter(where status='unmarked')) from pupil_marks),
   'roster',coalesce((select jsonb_agg(to_jsonb(q) order by lower(q.display_name),q.student_id) from (
    select student_id,display_name,student_number,status,leave_locked from page order by lower(display_name),student_id limit p_limit
   ) q),'[]'::jsonb),
   'has_more',(select count(*)>p_limit from page)
  )
 );
end $$;

create or replace function schools_private.lesson_attendance_roster(p_school_id uuid,p_lesson_id uuid,p_limit integer,p_offset integer) returns jsonb language plpgsql stable security definer set search_path='' as $$
declare l public.school_lessons;
begin
 if coalesce(p_limit,0) not between 1 and 100 or coalesce(p_offset,-1) not between 0 and 1000000 then raise exception 'Invalid attendance roster page' using errcode='22023'; end if;
 select * into l from public.school_lessons where school_id=p_school_id and id=p_lesson_id;
 if not found or not (schools_private.attendance_is_staff(p_school_id) or schools_private.attendance_owns_subject_lesson(l.school_id,l.class_id,l.teacher_user_id,l.subject_id)) then
   raise exception 'Lesson attendance not authorized' using errcode='42501';
 end if;
 return (select coalesce(jsonb_agg(to_jsonb(q) order by lower(q.display_name),q.student_id),'[]') from (
  select s.id as student_id,s.display_name,s.student_number,schools_private.leave_adjusted_status(a.status,schools_private.student_leave_covers(s.school_id,s.id,l.begins_at)) status,
    schools_private.student_leave_covers(s.school_id,s.id,l.begins_at) leave_locked from public.school_students s
   left join schools_private.lesson_attendance a on a.school_id=s.school_id and a.student_id=s.id and a.lesson_id=l.id
   where s.school_id=l.school_id and s.class_id=l.class_id
   order by lower(s.display_name),s.id limit p_limit offset p_offset
 ) q);
end $$;

create or replace function schools_private.attendance_subject_dashboard(p_school_id uuid,p_day date,p_branch_id uuid)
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
   select l.id,l.class_id,l.subject_id,s.name subject_name,l.begins_at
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
   select s.class_id,s.id pupil_id,l.subject_id,schools_private.leave_adjusted_status(a.status,schools_private.student_leave_covers(s.school_id,s.id,l.begins_at)) status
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

create or replace function schools_private.attendance_family_rollup(p_school_id uuid,p_day date,p_branch_id uuid,p_limit integer,p_offset integer)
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
    case when count(x.status)=0 then coalesce(d.status,'unmarked')
      when bool_or(x.status='present') then 'present'
      when bool_or(x.status='late') then 'late'
      when bool_or(x.status is null) then 'unmarked'
      when bool_or(x.status='absent') then 'absent'
      else 'excused' end status
   from roster r
   left join public.school_lessons l on l.school_id=p_school_id and l.class_id=r.class_id
    and l.begins_at>=p_day::timestamp at time zone 'UTC' and l.begins_at<(p_day+1)::timestamp at time zone 'UTC'
   left join schools_private.lesson_attendance m on m.school_id=p_school_id and m.lesson_id=l.id and m.student_id=r.student_id
   cross join lateral (select schools_private.leave_adjusted_status(m.status,
    schools_private.student_leave_covers(p_school_id,r.student_id,l.begins_at)) status) x
   left join public.school_attendance d on d.school_id=p_school_id and d.student_id=r.student_id and d.day=p_day
   group by r.student_id,r.display_name,r.student_number,r.class_id,d.status
  )
  select jsonb_build_object('roster',coalesce((select jsonb_agg(to_jsonb(q) order by lower(q.display_name),q.student_id) from (
     select * from statuses order by lower(display_name),student_id limit p_limit
    ) q),'[]'::jsonb),'has_more',(select count(*)>p_limit from roster))
 );
end $$;

commit;
