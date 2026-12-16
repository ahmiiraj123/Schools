begin;
-- Current scope is determined by subject links, not by the bridge rows kept by historical lesson foreign keys.
create view schools_private.current_teacher_classes as
 select distinct school_id,class_id,teacher_user_id from public.school_teacher_subjects;
revoke all on schools_private.current_teacher_classes from public,anon,authenticated;

-- Preserve previously saved timetable selections only where the teacher
-- already had the class link; do not grant new class access from old settings.
with candidates as (
 select distinct p.school_id,q.class_id,q.subject_id,q.teacher_user_id
 from public.school_timetable_plans p
 cross join lateral jsonb_to_recordset(p.config->'qualifications') q(class_id uuid,subject_id uuid,teacher_user_id uuid)
 join public.school_classes c on c.school_id=p.school_id and c.id=q.class_id and c.branch_id=p.branch_id
 join public.school_class_subjects j on j.school_id=p.school_id and j.class_id=q.class_id and j.subject_id=q.subject_id
 join schools_private.teacher_classes l on l.school_id=p.school_id and l.class_id=q.class_id and l.teacher_user_id=q.teacher_user_id
 join public.school_memberships m on m.school_id=l.school_id and m.user_id=l.teacher_user_id and m.role='teacher' and m.active
), agreed as (
 select school_id,class_id,subject_id,(array_agg(teacher_user_id))[1] teacher_user_id
 from candidates group by school_id,class_id,subject_id having count(*)=1
)
insert into public.school_teacher_subjects(school_id,class_id,subject_id,teacher_user_id)
select a.school_id,a.class_id,a.subject_id,a.teacher_user_id from agreed a
where not exists(select from public.school_teacher_subjects x where x.school_id=a.school_id and x.class_id=a.class_id and x.subject_id=a.subject_id)
on conflict do nothing;

create function schools_private.canonical_timetable_config(p_school uuid,p_branch uuid,p_config jsonb)
returns jsonb language sql stable set search_path='' as $$
 select case when jsonb_typeof(p_config)='object' then jsonb_set(p_config,'{qualifications}',coalesce((
  select jsonb_agg(jsonb_build_object('class_id',links.class_id,'subject_id',links.subject_id,'teacher_user_id',links.teacher_user_id)
   order by links.class_id,links.subject_id,links.teacher_user_id) from (
    select q.class_id,q.subject_id,(array_agg(q.teacher_user_id))[1] teacher_user_id
    from public.school_teacher_subjects q
    join public.school_classes c on c.school_id=q.school_id and c.id=q.class_id and c.branch_id=p_branch
    join public.school_memberships m on m.school_id=q.school_id and m.user_id=q.teacher_user_id and m.role='teacher' and m.active
    where q.school_id=p_school group by q.class_id,q.subject_id having count(*)=1
   ) links),'[]'::jsonb)) else p_config end
$$;
revoke all on function schools_private.canonical_timetable_config(uuid,uuid,jsonb) from public,anon,authenticated;

create or replace function schools_private.teachers_workspace(p_school_id uuid,p_branch_id uuid,p_teacher_id uuid,p_class_id uuid,
 p_subject_ids uuid[],p_expected_subjects uuid[],p_expected_linked boolean)
returns jsonb language plpgsql security definer set search_path to '' as $$
declare current_subjects uuid[]; desired uuid[]; assigned boolean; membership_active boolean;
begin
 if not coalesce(schools_private.has_role(p_school_id,array['owner','principal','vice_principal','administrator']::public.school_role[]),false) then
  raise exception 'Class management access required' using errcode='42501';
 end if;
 if p_branch_id is not null and not exists(select from public.school_branches b where b.school_id=p_school_id and b.id=p_branch_id) then
  raise exception 'Branch not available' using errcode='22023';
 end if;
 if p_teacher_id is null and p_class_id is null and p_subject_ids is null then
  return jsonb_build_object('teachers',coalesce((
   select jsonb_agg(to_jsonb(t) order by t.active desc,lower(t.name),t.id) from (
    select m.user_id id,coalesce(nullif(btrim(d.display_name),''),'Teacher · '||right(m.user_id::text,6)) name,m.active
    from public.school_memberships m left join public.school_staff_directory d on d.school_id=m.school_id and d.user_id=m.user_id
    where m.school_id=p_school_id and m.role='teacher'
   )t),'[]'::jsonb));
 end if;
 select m.active into membership_active from public.school_memberships m where m.school_id=p_school_id and m.user_id=p_teacher_id and m.role='teacher';
 if not found then raise exception 'Teacher is not available in this school' using errcode='42501';end if;
 if p_class_id is null and p_subject_ids is null then
  return jsonb_build_object('classes',coalesce((
   select jsonb_agg(to_jsonb(c) order by lower(c.branch),lower(c.name),c."year" desc,c.id) from (
    select c.id,c.name,c.academic_year as "year",b.name branch,(tc.subjects_count>0) linked,tc.subjects_count
    from public.school_classes c join public.school_branches b on b.school_id=c.school_id and b.id=c.branch_id
    cross join lateral (select count(*)::int as subjects_count from public.school_teacher_subjects tsl
      where tsl.school_id=c.school_id and tsl.class_id=c.id and tsl.teacher_user_id=p_teacher_id) tc
    where c.school_id=p_school_id and (p_branch_id is null or c.branch_id=p_branch_id)
   )c),'[]'::jsonb),'active',membership_active);
 end if;
 if p_subject_ids is not null then
  perform pg_advisory_xact_lock(hashtextextended(p_school_id::text,8141));
  perform schools_private.require_link_actor(p_school_id,p_teacher_id,'teacher',true);
  perform 1 from public.school_classes c where c.school_id=p_school_id and c.id=p_class_id and (p_branch_id is null or c.branch_id=p_branch_id) for update;
  if not found then raise exception 'Class not available in this branch' using errcode='22023';end if;
 elsif not exists(select from public.school_classes c where c.school_id=p_school_id and c.id=p_class_id and (p_branch_id is null or c.branch_id=p_branch_id)) then
  raise exception 'Class not available in this branch' using errcode='22023';
 end if;
 select exists(select from schools_private.current_teacher_classes tc where tc.school_id=p_school_id and tc.class_id=p_class_id and tc.teacher_user_id=p_teacher_id) into assigned;
 select coalesce(array_agg(t.subject_id order by t.subject_id),'{}'::uuid[]) into current_subjects
 from public.school_teacher_subjects t where t.school_id=p_school_id and t.class_id=p_class_id and t.teacher_user_id=p_teacher_id;
 if p_subject_ids is null then
  return jsonb_build_object('linked',assigned,'selected',current_subjects,'subjects',coalesce((
   select jsonb_agg(jsonb_build_object('id',s.id,'name',s.name,'assigned_elsewhere',owner.count>0,'assigned_teacher',owner.teacher_name) order by lower(s.name),s.id)
   from public.school_class_subjects j join public.school_subjects s on s.school_id=j.school_id and s.id=j.subject_id
   cross join lateral (
    select count(*) count,string_agg(coalesce(nullif(btrim(d.display_name),''),'Another teacher'),', ' order by d.display_name,t.teacher_user_id) teacher_name
    from public.school_teacher_subjects t
    left join public.school_staff_directory d on d.school_id=t.school_id and d.user_id=t.teacher_user_id
    where t.school_id=j.school_id and t.class_id=j.class_id and t.subject_id=j.subject_id and t.teacher_user_id<>p_teacher_id
   ) owner
   where j.school_id=p_school_id and j.class_id=p_class_id),'[]'::jsonb));
 end if;
 if cardinality(p_subject_ids)>500 or p_expected_subjects is null or cardinality(p_expected_subjects)>500
 or cardinality(p_subject_ids)<>(select count(distinct id) from unnest(p_subject_ids) id) then
  raise exception 'Invalid subject selection' using errcode='22023';
 end if;
 if assigned is distinct from p_expected_linked or current_subjects is distinct from array(select x from unnest(p_expected_subjects) x order by x) then
  raise exception 'These links changed. Reopen the class before saving.' using errcode='40001';
 end if;
 if exists(select from unnest(p_subject_ids) id where not exists(
  select from public.school_class_subjects j where j.school_id=p_school_id and j.class_id=p_class_id and j.subject_id=id)) then
  raise exception 'Choose only subjects from this class' using errcode='22023';
 end if;
 desired:=array(select x from unnest(p_subject_ids) x order by x);
 if desired is distinct from current_subjects then
  if cardinality(desired)>0 then
   insert into schools_private.teacher_classes(school_id,class_id,teacher_user_id) values(p_school_id,p_class_id,p_teacher_id) on conflict do nothing;
  end if;
  delete from public.school_teacher_subjects t where t.school_id=p_school_id and t.class_id=p_class_id and t.teacher_user_id=p_teacher_id and not(t.subject_id=any(desired));
  insert into public.school_teacher_subjects(school_id,class_id,teacher_user_id,subject_id)
    select p_school_id,p_class_id,p_teacher_id,id from unnest(desired) id on conflict (school_id,class_id,teacher_user_id,subject_id) do nothing;
  insert into schools_private.audit_log(school_id,actor_id,action,target_id,subject_user_id) values(p_school_id,auth.uid(),'teacher_class.links_saved',p_class_id,p_teacher_id);
 end if;
 return jsonb_build_object('linked',cardinality(desired)>0,'selected',desired);
end $$;

create or replace function schools_private.can_read_student(tenant uuid, student uuid)
returns boolean language sql stable security definer set search_path = ''
as $$ select
 schools_private.has_role(tenant,array['owner','principal','vice_principal','administrator']::public.school_role[])
 or exists(select 1 from public.school_students st where st.school_id=tenant and st.id=student and (
 (schools_private.has_role(tenant,array['student']::public.school_role[]) and st.user_id=(select auth.uid()))
 or (schools_private.has_role(tenant,array['parent']::public.school_role[]) and exists(select 1 from schools_private.guardians g where g.school_id=tenant and g.student_id=student and g.guardian_user_id=(select auth.uid())))
 or (schools_private.has_role(tenant,array['teacher']::public.school_role[]) and exists(select 1 from schools_private.current_teacher_classes t where t.school_id=tenant and t.class_id=st.class_id and t.teacher_user_id=(select auth.uid())))
 )); $$;

create or replace function schools_private.academic_teacher(t uuid,c uuid) returns boolean language sql stable security definer set search_path='' as $$select schools_private.has_role(t,array['teacher']::public.school_role[]) and exists(select 1 from schools_private.current_teacher_classes tc where tc.school_id=t and tc.class_id=c and tc.teacher_user_id=(select auth.uid()))$$;

create or replace function schools_private.write_set_attendance(p_school_id uuid,p_student_id uuid,p_day date,p_status text) returns void language plpgsql security definer set search_path='' as $$
begin
 if not schools_private.has_role(p_school_id,array['owner','principal','vice_principal','administrator']::public.school_role[])
 and not (schools_private.has_role(p_school_id,array['teacher']::public.school_role[]) and exists(
 select 1 from public.school_students s join schools_private.current_teacher_classes c on c.school_id=s.school_id and c.class_id=s.class_id
 where s.school_id=p_school_id and s.id=p_student_id and c.teacher_user_id=auth.uid()))
 then raise exception 'Attendance change not authorized' using errcode='42501'; end if;
 insert into public.school_attendance values(p_school_id,p_student_id,p_day,p_status)
 on conflict(school_id,student_id,day) do update set status=excluded.status where public.school_attendance.status is distinct from excluded.status;
 if not found then raise exception 'Attendance unchanged'; end if;
 perform schools_private.log_write(p_school_id,'attendance.'||p_status,p_student_id); end;
$$;

create or replace function schools_private.class_teacher_links(p_school_id uuid,p_class_id uuid) returns table(user_id uuid, membership_active boolean)
language plpgsql stable security definer set search_path='' as $$
begin
 perform schools_private.require_staff(p_school_id,false);
 return query select t.teacher_user_id,coalesce(m.active,false) from schools_private.current_teacher_classes t
 left join public.school_memberships m on m.school_id=t.school_id and m.user_id=t.teacher_user_id and m.role='teacher'
 where t.school_id=p_school_id and t.class_id=p_class_id order by t.teacher_user_id;
end;
$$;

create or replace function schools_private.timetable_teachers(p_school_id uuid,p_class_id uuid)
returns table(user_id uuid,display_name text,email text,membership_active boolean,assigned boolean)
language plpgsql stable security definer set search_path='' as $$
begin
 if not schools_private.academic_lead(p_school_id) then
  raise exception 'School timetable access required' using errcode='42501';
 end if;
 if p_class_id is not null and not exists(select 1 from public.school_classes c where c.school_id=p_school_id and c.id=p_class_id) then
  raise exception 'Class not found in this school' using errcode='22023';
 end if;
 return query
 with teachers as (
  select m.user_id from public.school_memberships m where m.school_id=p_school_id and m.role='teacher' and m.active
  union
  select tc.teacher_user_id from schools_private.current_teacher_classes tc where tc.school_id=p_school_id and tc.class_id=p_class_id
 )
 select t.user_id,nullif(btrim(d.display_name),''),case when u.email_confirmed_at is not null then u.email::text end,
        coalesce(m.active,false),tc.teacher_user_id is not null
 from teachers t
 join auth.users u on u.id=t.user_id
 left join public.school_staff_directory d on d.school_id=p_school_id and d.user_id=t.user_id
 left join public.school_memberships m on m.school_id=p_school_id and m.user_id=t.user_id and m.role='teacher'
 left join schools_private.current_teacher_classes tc on tc.school_id=p_school_id and tc.teacher_user_id=t.user_id and tc.class_id=p_class_id
 order by lower(coalesce(nullif(btrim(d.display_name),''),case when u.email_confirmed_at is not null then u.email::text end,'')),t.user_id;
end $$;

create or replace function schools_private.family_teacher(p_school uuid,p_student uuid,p_user uuid) returns boolean
language sql stable security definer set search_path='' as $$
select (select auth.uid())=p_user and schools_private.has_role(p_school,array['teacher']::public.school_role[])
 and exists(select 1 from public.school_students s join schools_private.current_teacher_classes tc on tc.school_id=s.school_id and tc.class_id=s.class_id
 where s.school_id=p_school and s.id=p_student and tc.teacher_user_id=p_user)
$$;

create or replace function public.schools_family_request_meeting(p_school_id uuid,p_student_id uuid,p_teacher_user_id uuid,p_starts_at timestamptz) returns uuid language plpgsql security definer set search_path='' as $$
declare result uuid; meeting public.school_family_appointments%rowtype;
begin
 if (select auth.uid()) is null then raise exception 'Sign in required' using errcode='42501'; end if;
 if schools_private.family_guardian(p_school_id,p_student_id,(select auth.uid())) is not true then raise exception 'Verified guardian required' using errcode='42501'; end if;
 if p_starts_at is null or not isfinite(p_starts_at) or p_starts_at <= now() or p_starts_at > now()+interval '90 days' then raise exception 'Choose a slot within 90 days' using errcode='22023'; end if;
 if not exists(select 1 from public.school_students s
 join schools_private.current_teacher_classes tc on tc.school_id=s.school_id and tc.class_id=s.class_id
 join public.school_memberships tm on tm.school_id=tc.school_id and tm.user_id=tc.teacher_user_id and tm.role='teacher' and tm.active
 where s.school_id=p_school_id and s.id=p_student_id and tc.teacher_user_id=p_teacher_user_id) then raise exception 'Teacher unavailable' using errcode='22023'; end if;
 insert into public.school_family_appointments(school_id,student_id,teacher_user_id,guardian_user_id,starts_at) values (p_school_id,p_student_id,p_teacher_user_id,(select auth.uid()),p_starts_at) returning id into result;
 return result;
end;
$$;

create or replace function public.schools_family_respond_meeting(p_school_id uuid,p_appointment_id uuid,p_accept boolean) returns uuid language plpgsql security definer set search_path='' as $$
declare result uuid; meeting public.school_family_appointments%rowtype;
begin
 if (select auth.uid()) is null then raise exception 'Sign in required' using errcode='42501'; end if;
 select * into meeting from public.school_family_appointments where school_id=p_school_id and id=p_appointment_id for update;
 if not found or not (schools_private.family_staff(p_school_id) or schools_private.family_teacher(p_school_id,meeting.student_id,meeting.teacher_user_id)) then raise exception 'Meeting unavailable' using errcode='42501'; end if;
 if p_accept is null or meeting.status<>'requested' or meeting.starts_at<=now() then raise exception 'Meeting is no longer awaiting a decision' using errcode='22023'; end if;
 if p_accept and (not exists(select 1 from public.school_students s
 join schools_private.current_teacher_classes tc on tc.school_id=s.school_id and tc.class_id=s.class_id
 join public.school_memberships tm on tm.school_id=tc.school_id and tm.user_id=tc.teacher_user_id and tm.role='teacher' and tm.active
 where s.school_id=p_school_id and s.id=meeting.student_id and tc.teacher_user_id=meeting.teacher_user_id) or not exists(
 select 1 from schools_private.guardians g join public.school_memberships gm on gm.school_id=g.school_id and gm.user_id=g.guardian_user_id and gm.role='parent' and gm.active
 where g.school_id=p_school_id and g.student_id=meeting.student_id and g.guardian_user_id=meeting.guardian_user_id)) then raise exception 'Teacher or guardian access changed' using errcode='22023'; end if;
 update public.school_family_appointments set status=case when p_accept then 'confirmed' else 'declined' end where school_id=p_school_id and id=p_appointment_id returning id into result;
 return result;
end;
$$;

create or replace function schools_private.family_teacher_options(t uuid,s uuid)
returns table(user_id uuid,display_name text)
language plpgsql stable security definer set search_path='' as $$
begin
  if auth.uid() is null or not schools_private.family_guardian(t,s,(select auth.uid())) then
    raise exception 'Verified guardian required' using errcode='42501';
  end if;
  return query
    select tc.teacher_user_id,coalesce(d.display_name,'Assigned teacher')
    from public.school_students st
    join schools_private.current_teacher_classes tc on tc.school_id=st.school_id and tc.class_id=st.class_id
    join public.school_memberships tm on tm.school_id=tc.school_id and tm.user_id=tc.teacher_user_id and tm.role='teacher' and tm.active
    left join public.school_staff_directory d on d.school_id=tc.school_id and d.user_id=tc.teacher_user_id
    where st.school_id=t and st.id=s
    order by coalesce(d.display_name,'Assigned teacher'),tc.teacher_user_id limit 100;
end $$;


create function schools_private.attendance_owns_subject_lesson(t uuid,c uuid,teacher uuid,subject uuid)
returns boolean language sql stable set search_path='' as $$
 select schools_private.has_role(t,array['teacher']::public.school_role[]) and teacher=(select auth.uid())
  and exists(select from public.school_teacher_subjects q where q.school_id=t and q.class_id=c and q.teacher_user_id=teacher and q.subject_id=subject)
$$;
revoke all on function schools_private.attendance_owns_subject_lesson(uuid,uuid,uuid,uuid) from public,anon,authenticated;

create or replace function schools_private.attendance_lessons(p_school_id uuid,p_day date,p_class_id uuid,p_subject_id uuid,p_branch_id uuid) returns jsonb language plpgsql stable security definer set search_path='' as $$
declare staff boolean:=schools_private.attendance_is_staff(p_school_id);
begin
 if not staff and not schools_private.has_role(p_school_id,array['teacher']::public.school_role[]) then raise exception 'Attendance access not authorized' using errcode='42501'; end if;
 if p_day is null or not isfinite(p_day) then raise exception 'Choose a valid UTC attendance date' using errcode='22023'; end if;
 return (select coalesce(jsonb_agg(to_jsonb(q) order by q.begins_at,q.id),'[]') from (
   select l.id,l.class_id,c.name as class_name,l.subject_id,s.name as subject_name,l.begins_at,l.ends_at
   from public.school_lessons l join public.school_classes c on c.school_id=l.school_id and c.id=l.class_id
    join public.school_subjects s on s.school_id=l.school_id and s.id=l.subject_id
   where l.school_id=p_school_id and l.begins_at>=p_day::timestamp at time zone 'UTC'
    and l.begins_at<(p_day+1)::timestamp at time zone 'UTC'
    and (p_class_id is null or l.class_id=p_class_id) and (p_subject_id is null or l.subject_id=p_subject_id)
    and (p_branch_id is null or c.branch_id=p_branch_id)
    and (staff or schools_private.attendance_owns_subject_lesson(l.school_id,l.class_id,l.teacher_user_id,l.subject_id))
   order by l.begins_at,l.id
 ) q);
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
  select s.id as student_id,s.display_name,s.student_number,a.status from public.school_students s
   left join schools_private.lesson_attendance a on a.school_id=s.school_id and a.student_id=s.id and a.lesson_id=l.id
   where s.school_id=l.school_id and s.class_id=l.class_id
   order by lower(s.display_name),s.id limit p_limit offset p_offset
 ) q);
end $$;

create or replace function schools_private.mark_lesson_attendance(p_school_id uuid,p_lesson_id uuid,p_student_id uuid,p_status text) returns uuid language plpgsql security definer set search_path='' as $$
declare l public.school_lessons; mark_id uuid; staff boolean:=schools_private.attendance_is_staff(p_school_id);
begin
 if not staff and not schools_private.has_role(p_school_id,array['teacher']::public.school_role[]) then raise exception 'Lesson attendance not authorized' using errcode='42501'; end if;
 if p_status is null or p_status not in ('present','absent','late','excused') then raise exception 'Invalid lesson attendance status' using errcode='22023'; end if;
 select * into l from public.school_lessons where school_id=p_school_id and id=p_lesson_id for share;
 if not found or not (staff or schools_private.attendance_owns_subject_lesson(l.school_id,l.class_id,l.teacher_user_id,l.subject_id)) then
   raise exception 'Lesson attendance not authorized' using errcode='42501';
 end if;
 if not staff then
   perform 1 from public.school_teacher_subjects t where t.school_id=l.school_id and t.class_id=l.class_id and t.subject_id=l.subject_id and t.teacher_user_id=auth.uid() for key share;
   if not found then raise exception 'Lesson attendance not authorized' using errcode='42501'; end if;
 end if;
 perform 1 from public.school_students s where s.school_id=l.school_id and s.class_id=l.class_id and s.id=p_student_id for share;
 if not found then raise exception 'Student is not in the lesson class' using errcode='42501'; end if;
 insert into schools_private.lesson_attendance as a(school_id,lesson_id,student_id,status,marked_by)
 values(l.school_id,l.id,p_student_id,p_status,auth.uid())
 on conflict(school_id,lesson_id,student_id) do update set status=excluded.status,marked_by=excluded.marked_by,updated_at=now()
 where a.status is distinct from excluded.status returning id into mark_id;
 if found then perform schools_private.log_write(p_school_id,'lesson.attendance.'||p_status,mark_id);
 else select id into mark_id from schools_private.lesson_attendance where school_id=p_school_id and lesson_id=p_lesson_id and student_id=p_student_id;
 end if;
 return mark_id;
end $$;

create or replace function schools_private.guard_lesson_teacher()
returns trigger language plpgsql security definer set search_path to '' as $$
begin
 select c.branch_id into new.branch_id from public.school_classes c where c.school_id=new.school_id and c.id=new.class_id;
 if not found then raise exception 'Choose a class in this school' using errcode='22023'; end if;
 new.room:=lower(btrim(new.room));
 -- A branch move cascades through the FK without changing an already scheduled teacher.
 if tg_op='UPDATE' and (new.school_id,new.class_id,new.subject_id,new.teacher_user_id,new.begins_at,new.ends_at,new.room)
  is not distinct from (old.school_id,old.class_id,old.subject_id,old.teacher_user_id,old.begins_at,old.ends_at,old.room) then
  return new;
 end if;
 perform 1 from public.school_memberships m where m.school_id=new.school_id and m.user_id=new.teacher_user_id and m.role='teacher' and m.active for share;
 if not found then raise exception 'Choose an active teacher from this school' using errcode='42501'; end if;
 if not exists(select from public.school_teacher_subjects q where q.school_id=new.school_id and q.class_id=new.class_id and q.subject_id=new.subject_id and q.teacher_user_id=new.teacher_user_id for key share) then
  raise exception 'Link this teacher to the class subject in Teachers before scheduling.' using errcode='P0016';
 end if;
 return new;
end $$;

create or replace function schools_private.set_teacher_assignment(p_school_id uuid,p_class_id uuid,p_user_id uuid,p_active boolean) returns void
language plpgsql volatile security definer set search_path='' as $$
begin
 perform pg_advisory_xact_lock(hashtextextended(p_school_id::text,8141));
 perform schools_private.require_link_actor(p_school_id,p_user_id,'teacher',p_active);
 if not exists(select 1 from public.school_classes where school_id=p_school_id and id=p_class_id) then raise exception 'Class not available'; end if;
 if p_active then
  raise exception 'Link a class subject rather than the class alone.' using errcode='P0016';
 end if;
 perform 1 from public.school_classes c where c.school_id=p_school_id and c.id=p_class_id for update;
 delete from public.school_teacher_subjects where school_id=p_school_id and class_id=p_class_id and teacher_user_id=p_user_id;
 if not found then raise exception 'Link unchanged or not available';end if;
 insert into schools_private.audit_log(school_id,actor_id,action,target_id,subject_user_id)
 values(p_school_id,auth.uid(),'set_teacher_assignment.'||case when p_active then 'link' else 'unlink' end,p_class_id,p_user_id);
end;
$$;

create or replace function schools_private.set_class_teacher_subject(p_school_id uuid,p_class_id uuid,p_user_id uuid,p_subject_id uuid,p_active boolean)
returns boolean language plpgsql security definer set search_path to '' as $$
begin
 if not coalesce(schools_private.has_role(p_school_id,array['owner','principal','vice_principal','administrator']::public.school_role[]),false) then
  raise exception 'Class management access required' using errcode='42501';
 end if;
 perform pg_advisory_xact_lock(hashtextextended(p_school_id::text,8141));
 perform schools_private.require_link_actor(p_school_id,p_user_id,'teacher',p_active);
 perform 1 from public.school_classes where school_id=p_school_id and id=p_class_id for update;
 if not found then raise exception 'Class not available' using errcode='22023'; end if;
 if p_subject_id is null or not exists(select 1 from public.school_class_subjects where school_id=p_school_id and class_id=p_class_id and subject_id=p_subject_id) then
  raise exception 'Select a subject assigned to this class' using errcode='22023';
 end if;
 if p_active then
  insert into schools_private.teacher_classes(school_id,class_id,teacher_user_id) values(p_school_id,p_class_id,p_user_id) on conflict do nothing;
  insert into public.school_teacher_subjects(school_id,class_id,teacher_user_id,subject_id)
   values(p_school_id,p_class_id,p_user_id,p_subject_id) on conflict (school_id,class_id,teacher_user_id,subject_id) do nothing;
 else
  delete from public.school_teacher_subjects where school_id=p_school_id and class_id=p_class_id and teacher_user_id=p_user_id and subject_id=p_subject_id;
 end if;
 if found then
  insert into schools_private.audit_log(school_id,actor_id,action,target_id,subject_user_id)
  values(p_school_id,auth.uid(),'teacher_subject.'||case when p_active then 'link' else 'unlink' end,p_class_id,p_user_id);
 end if;
 return true;
end $$;

create or replace function schools_private.load_timetable_plan(p_school_id uuid,p_branch_id uuid)
returns jsonb language plpgsql stable security definer set search_path to '' as $$
declare cfg jsonb; v integer;
begin
 if not schools_private.planner_allowed(p_school_id) or not exists(select from public.school_branches where school_id=p_school_id and id=p_branch_id) then
  raise exception 'Branch timetable unavailable' using errcode='42501';
 end if;
 select schools_private.canonical_timetable_config(p_school_id,p_branch_id,config),version into cfg,v from public.school_timetable_plans where school_id=p_school_id and branch_id=p_branch_id;
 return jsonb_build_object('config',cfg,'version',coalesce(v,0),'time_zone',schools_private.planning_zone(p_school_id));
end $$;

create or replace function schools_private.save_timetable_plan(p_school_id uuid,p_branch_id uuid,p_version integer,p_config jsonb)
returns integer language plpgsql security definer set search_path to '' as $$
declare v integer; d1 time; d2 time; b1 time; b2 time; mins integer; zone text; curr jsonb;
begin
 if not schools_private.planner_allowed(p_school_id) or not exists(select from public.school_branches where school_id=p_school_id and id=p_branch_id) then
  raise exception 'Branch timetable unavailable' using errcode='42501';
 end if;
 perform pg_advisory_xact_lock(hashtextextended(p_school_id::text,8141));
 select version,config into v,curr from public.school_timetable_plans where school_id=p_school_id and branch_id=p_branch_id;
 if coalesce(v,0) is distinct from p_version then raise exception 'Settings changed. Reload before saving.' using errcode='40001'; end if;
 if p_config is null or jsonb_typeof(p_config) is distinct from 'object'
 or jsonb_typeof(p_config->'days') is distinct from 'array' or jsonb_typeof(p_config->'requirements') is distinct from 'array'
 or pg_column_size(p_config)>500000 then
  raise exception 'Invalid settings' using errcode='22023';
 end if;
 p_config:=schools_private.canonical_timetable_config(p_school_id,p_branch_id,p_config);
 d1:=(p_config->>'start')::time;d2:=(p_config->>'end')::time;mins:=(p_config->>'minutes')::int;
 b1:=(p_config->>'break_start')::time;b2:=(p_config->>'break_end')::time;
 if d1 is null or d2 is null or mins is null or mins not between 15 and 180 or extract(epoch from d2-d1) not between mins*60 and 43200
 or (b1 is null)<>(b2 is null) or (b1 is not null and not (b1>=d1 and b2<=d2 and b1<b2))
 or jsonb_array_length(p_config->'days') not between 1 and 7
 or exists(select from jsonb_array_elements_text(p_config->'days') v(day) where day is null or day::int not between 1 and 7)
 or exists(select from jsonb_array_elements_text(p_config->'days') v(day) group by day having count(*)>1)
 then raise exception 'Invalid hours, teaching days, or break' using errcode='22023'; end if;
 if jsonb_array_length(p_config->'requirements')>300 or jsonb_array_length(p_config->'qualifications')>2500
 or coalesce((select sum(periods) from jsonb_to_recordset(p_config->'requirements') as r(class_id uuid,subject_id uuid,periods int)),0)>350
 or exists(select from jsonb_to_recordset(p_config->'requirements') as r(class_id uuid,subject_id uuid,periods int)
  where r.periods is null or r.periods not between 1 and 15 or not exists(
   select from public.school_class_subjects a join public.school_classes c on c.school_id=a.school_id and c.id=a.class_id
   where a.school_id=p_school_id and c.branch_id=p_branch_id and a.class_id=r.class_id and a.subject_id=r.subject_id))
 or exists(select from jsonb_to_recordset(p_config->'requirements') as r(class_id uuid,subject_id uuid,periods int)
  group by r.class_id,r.subject_id having count(*)>1)
 or exists(select from jsonb_to_recordset(p_config->'qualifications') as r(class_id uuid,subject_id uuid,teacher_user_id uuid)
  where not exists(select from public.school_class_subjects a join public.school_classes c on c.school_id=a.school_id and c.id=a.class_id
    where a.school_id=p_school_id and c.branch_id=p_branch_id and a.class_id=r.class_id and a.subject_id=r.subject_id)
    or not exists(select from public.school_memberships m where m.school_id=p_school_id and m.user_id=r.teacher_user_id and m.role='teacher' and m.active))
 or exists(select from jsonb_to_recordset(p_config->'qualifications') as r(class_id uuid,subject_id uuid,teacher_user_id uuid)
  group by r.class_id,r.subject_id having count(*)>1)
 then raise exception 'Use only one active teacher per class and subject, and choose records from this branch' using errcode='22023'; end if;
 zone:=schools_private.planning_zone(p_school_id);
 if b1 is not null and (curr is null or (curr->'days',curr->>'break_start',curr->>'break_end') is distinct from (p_config->'days',p_config->>'break_start',p_config->>'break_end'))
 and exists(select from public.school_lessons l where l.school_id=p_school_id and l.branch_id=p_branch_id and l.ends_at>statement_timestamp()
   and schools_private.period_hits_break(p_config,l.begins_at,l.ends_at,zone))
 then raise exception 'Break overlaps a future period already scheduled in this branch' using errcode='P0003'; end if;
 insert into public.school_timetable_plans(school_id,branch_id,config,version) values(p_school_id,p_branch_id,p_config,coalesce(v,0)+1)
 on conflict(school_id,branch_id) do update set config=excluded.config,version=excluded.version;
 return coalesce(v,0)+1;
end $$;

create or replace function schools_private.preview_timetable_window(p_school_id uuid,p_branch_id uuid,p_week date,p_from date,p_until date)
returns jsonb language plpgsql stable security definer set search_path to '' as $$
declare cfg jsonb; v integer; zone text; mins integer; d1 time;d2 time;b1 time;b2 time;
 req record; pick record; slotlist jsonb:='[]'; missing jsonb:='[]'; windows jsonb; existing jsonb; already int; needed int; k int; scheduled int:=0; carried int:=0;
begin
 if not schools_private.planner_allowed(p_school_id) or not exists(select from public.school_branches where school_id=p_school_id and id=p_branch_id) then
  raise exception 'Branch timetable unavailable' using errcode='42501';
 end if;
 zone:=schools_private.planning_zone(p_school_id);
 if p_week is null or not isfinite(p_week) or extract(isodow from p_week)<>1
   or p_from is null or p_until is null or p_from<p_week or p_until>p_week+7 or p_from>=p_until
   or p_week<date_trunc('week',statement_timestamp() at time zone zone)::date
   or p_week>(statement_timestamp() at time zone zone)::date+180 then
  raise exception 'Choose a Monday within the next 180 days' using errcode='22023';
 end if;
 select schools_private.canonical_timetable_config(p_school_id,p_branch_id,config),version into cfg,v from public.school_timetable_plans where school_id=p_school_id and branch_id=p_branch_id;
 if cfg is null then raise exception 'Save this branch’s timetable settings first' using errcode='22023'; end if;
 if exists(select from jsonb_to_recordset(cfg->'qualifications') z(class_id uuid,subject_id uuid) group by z.class_id,z.subject_id having count(*)>1) then raise exception 'Assign only one teacher per class and subject in settings' using errcode='P0004'; end if;
 mins:=(cfg->>'minutes')::int; d1:=(cfg->>'start')::time;d2:=(cfg->>'end')::time;b1:=(cfg->>'break_start')::time;b2:=(cfg->>'break_end')::time;
 select coalesce(jsonb_agg(jsonb_build_object('begins_at',s.at,'ends_at',s.at+make_interval(mins=>mins),'weekday',i+1) order by s.at),'[]') into windows
 from generate_series(0,6) i
 cross join lateral(values(d1,coalesce(b1,d2)),(b2,d2)) as w(a,b)
 cross join lateral generate_series((((p_week+i)+w.a) at time zone zone),(((p_week+i)+w.b) at time zone zone)-make_interval(mins=>mins),make_interval(mins=>mins)) s(at)
 where p_week+i>=p_from and p_week+i<p_until and (i+1) in(select value::int from jsonb_array_elements_text(cfg->'days')) and s.at>=statement_timestamp();
 select coalesce(jsonb_agg(jsonb_build_object('class_id',l.class_id,'subject_id',l.subject_id,'teacher_user_id',l.teacher_user_id,
    'room',l.room,'branch_id',l.branch_id,'begins_at',l.begins_at,'ends_at',l.ends_at,'weekday',extract(isodow from l.begins_at at time zone zone)::int)),'[]') into existing
 from public.school_lessons l where l.school_id=p_school_id and l.begins_at<((p_week+7)::timestamp at time zone zone)
 and l.ends_at>(p_week::timestamp at time zone zone);
 for req in
  with available as (
   select x.class_id,x.subject_id,array_agg(distinct x.teacher_user_id order by x.teacher_user_id) as teachers
    from jsonb_to_recordset(cfg->'qualifications') x(class_id uuid,subject_id uuid,teacher_user_id uuid)
    join public.school_memberships m on m.school_id=p_school_id and m.user_id=x.teacher_user_id and m.role='teacher' and m.active
    group by x.class_id,x.subject_id
  )
  select r.*,c.name as class_name,lower(btrim(c.room_number)) as room,s.name as subject_name,a.teachers
  from jsonb_to_recordset(cfg->'requirements') r(class_id uuid,subject_id uuid,periods int)
  left join public.school_classes c on c.school_id=p_school_id and c.branch_id=p_branch_id and c.id=r.class_id
  left join public.school_subjects s on s.school_id=p_school_id and s.id=r.subject_id
  left join available a on a.class_id=r.class_id and a.subject_id=r.subject_id
  order by cardinality(a.teachers) asc nulls first,r.periods desc,r.class_id,r.subject_id
 loop
  select least(req.periods,count(*)::int) into already from jsonb_to_recordset(existing) b(class_id uuid,subject_id uuid,begins_at timestamptz)
    where b.class_id=req.class_id and b.subject_id=req.subject_id and b.begins_at>=(p_from::timestamp at time zone zone) and b.begins_at<(p_until::timestamp at time zone zone);
  carried:=carried+already; needed:=req.periods-already;
  if needed<=0 then continue; end if;
  if req.class_name is null or not exists(select from public.school_class_subjects where school_id=p_school_id and class_id=req.class_id and subject_id=req.subject_id) then
   missing:=missing||jsonb_build_array(jsonb_build_object('class_id',req.class_id,'class_name',req.class_name,'subject_name',req.subject_name,'count',needed,'reason','Class subject is no longer assigned'));
   continue;
  end if;
  if not exists(select from public.school_timetable_rooms where school_id=p_school_id and branch_id=p_branch_id and available) or coalesce(cardinality(req.teachers),0)=0 then
   missing:=missing||jsonb_build_array(jsonb_build_object('class_id',req.class_id,'class_name',req.class_name,'subject_name',req.subject_name,'count',needed,
    'reason',case when coalesce(cardinality(req.teachers),0)=0 then 'No eligible active teacher' else 'No available rooms in this branch' end));
   continue;
  end if;
  for k in 1..needed loop
   with busy as materialized (
    select * from jsonb_to_recordset(existing||slotlist)
      as row(class_id uuid,subject_id uuid,teacher_user_id uuid,room text,branch_id uuid,begins_at timestamptz,ends_at timestamptz,weekday int)
   )
   select w.begins_at,w.ends_at,w.weekday,u.teacher,r.room_key as room into pick
   from jsonb_to_recordset(windows) w(begins_at timestamptz,ends_at timestamptz,weekday int)
   cross join unnest(req.teachers) u(teacher)
   cross join public.school_timetable_rooms r
   where r.school_id=p_school_id and r.branch_id=p_branch_id and r.available and not exists(
    select from busy
    where (busy.class_id=req.class_id or busy.teacher_user_id=u.teacher or (busy.branch_id=p_branch_id and busy.room=r.room_key))
      and busy.begins_at<w.ends_at and w.begins_at<busy.ends_at
   )
   order by (select count(*) from busy b
    where b.class_id=req.class_id and b.subject_id=req.subject_id and b.weekday=w.weekday),
    w.begins_at,(r.room_key is distinct from req.room),r.room_key,u.teacher limit 1;
   if not found then
    missing:=missing||jsonb_build_array(jsonb_build_object('class_id',req.class_id,'class_name',req.class_name,'subject_name',req.subject_name,'count',needed-k+1,'reason','No conflict-free time remains'));exit;
   end if;
   slotlist:=slotlist||jsonb_build_array(jsonb_build_object('class_id',req.class_id,'subject_id',req.subject_id,
    'teacher_user_id',pick.teacher,'class_name',req.class_name,'subject_name',req.subject_name,
    'teacher_name',coalesce((select display_name from public.school_staff_directory where school_id=p_school_id and user_id=pick.teacher),'Teacher'),
    'room',pick.room,'branch_id',p_branch_id,'begins_at',pick.begins_at,'ends_at',pick.ends_at,'weekday',pick.weekday));
   scheduled:=scheduled+1;
  end loop;
 end loop;
 return jsonb_build_object('version',v,'time_zone',zone,'already',carried,'scheduled',scheduled,'slots',slotlist,'missing',missing);
end $$;

create or replace function schools_private.repeat_timetable_month(p_school uuid, p_branch uuid, p_month date, p_pattern jsonb)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
 with context as materialized (
  select schools_private.planning_zone(p_school) as zone,schools_private.canonical_timetable_config(p_school,p_branch,p.config) as config
  from public.school_timetable_plans p where p.school_id=p_school and p.branch_id=p_branch
 ), proposed as materialized (
  select d.day,p.*,((d.day+p.starts) at time zone c.zone) as begins_at,((d.day+p.ends) at time zone c.zone) as ends_at,c.zone,c.config
  from context c cross join lateral (
   select p_month+i as day from generate_series(0,((p_month+interval '1 month')::date-p_month)-1) i
  ) d join jsonb_to_recordset(p_pattern) p(class_id uuid,subject_id uuid,teacher_user_id uuid,room text,weekday int,starts time,ends time)
   on p.weekday=extract(isodow from d.day)::int
 ), evaluated as materialized (
  select q.*,coalesce(c.name,'Class removed') as class_name,coalesce(s.name,'Subject removed') as subject_name,
   coalesce(sd.display_name,'Teacher') as teacher_name,
   case
    when exists(select from public.school_lessons l where l.school_id=p_school and l.class_id=q.class_id and l.subject_id=q.subject_id and l.teacher_user_id=q.teacher_user_id and l.room=q.room and l.begins_at=q.begins_at and l.ends_at=q.ends_at) then 'already'
    when c.id is null or not exists(select from public.school_class_subjects cs where cs.school_id=p_school and cs.class_id=q.class_id and cs.subject_id=q.subject_id) then 'Class or subject no longer available'
    when not exists(select from public.school_memberships m where m.school_id=p_school and m.role='teacher' and m.active and m.user_id=q.teacher_user_id)
      or not exists(select from jsonb_to_recordset(q.config->'qualifications') z(class_id uuid,subject_id uuid,teacher_user_id uuid)
       where (z.class_id,z.subject_id,z.teacher_user_id)=(q.class_id,q.subject_id,q.teacher_user_id))
      then 'Teacher is no longer eligible'
    when not exists(select from public.school_timetable_rooms r where r.school_id=p_school and r.branch_id=p_branch and r.room_key=q.room and r.available) then 'Room unavailable'
    when not exists(select from jsonb_array_elements_text(q.config->'days') w(d) where w.d::int=q.weekday)
      or q.starts<(q.config->>'start')::time or q.ends>(q.config->>'end')::time
      or q.ends_at<=q.begins_at or q.ends_at-q.begins_at>interval '12 hours'
      or schools_private.period_hits_break(q.config,q.begins_at,q.ends_at,q.zone)
      then 'Outside current hours or overlaps a break'
    when exists(select from public.school_lessons l where l.school_id=p_school
       and (l.class_id=q.class_id or l.teacher_user_id=q.teacher_user_id or (l.branch_id=p_branch and l.room=q.room))
       and l.begins_at<q.ends_at and q.begins_at<l.ends_at) then 'Class, teacher or room conflict'
    else 'ready'
   end result
  from proposed q
  left join public.school_classes c on c.school_id=p_school and c.branch_id=p_branch and c.id=q.class_id
  left join public.school_subjects s on s.school_id=p_school and s.id=q.subject_id
  left join public.school_staff_directory sd on sd.school_id=p_school and sd.user_id=q.teacher_user_id
  where q.begins_at>=statement_timestamp()
 ), summaries as (
  select class_name,subject_name,result as reason,count(*) as count
  from evaluated where result not in ('ready','already') group by 1,2,3
 )
 select jsonb_build_object(
  'slots',coalesce((select jsonb_agg(jsonb_build_object('class_id',class_id,'subject_id',subject_id,'teacher_user_id',teacher_user_id,
    'class_name',class_name,'subject_name',subject_name,'teacher_name',teacher_name,'room',room,'begins_at',begins_at,'ends_at',ends_at)
    order by begins_at,class_id,subject_id) from evaluated where result='ready'),'[]'),
  'missing',coalesce((select jsonb_agg(to_jsonb(s) order by class_name,subject_name,reason) from summaries s),'[]'),
  'already',(select count(*) from evaluated where result='already')
 )
$function$;

create or replace function schools_private.preview_timetable_period(p_school_id uuid,p_branch_id uuid,p_mode text,p_start date)
returns jsonb language plpgsql stable security definer set search_path to '' as $$
declare zone text; d date; first_monday date; next_month date; work jsonb; tpl jsonb; allslots jsonb:='[]'; missing jsonb:='[]'; carried int:=0; config jsonb; rev int; t date;
begin
 if not schools_private.planner_allowed(p_school_id) or not exists(select from public.school_branches where school_id=p_school_id and id=p_branch_id) then raise exception 'Branch timetable unavailable' using errcode='42501';end if;
 if p_mode='weekly' then return schools_private.preview_auto_timetable(p_school_id,p_branch_id,p_start);end if;
 zone:=schools_private.planning_zone(p_school_id);t:=(statement_timestamp() at time zone zone)::date;
 if p_mode is null or p_mode not in ('monthly','rolling') or p_start is null or extract(day from p_start)<>1 or p_start<date_trunc('month',t)::date or p_start>t+145 then
  raise exception 'Choose a month within the next five months' using errcode='22023';end if;
 select schools_private.canonical_timetable_config(p_school_id,p_branch_id,p.config),p.version into config,rev from public.school_timetable_plans p where school_id=p_school_id and branch_id=p_branch_id;
 if config is null then raise exception 'Save the branch settings first' using errcode='22023';end if;
 next_month:=(p_start+interval '1 month')::date;
 first_monday:=greatest(date_trunc('week',p_start)::date,date_trunc('week',t)::date);
 if p_mode='monthly' then
  d:=first_monday;
  while d<next_month loop
   work:=schools_private.preview_timetable_window(p_school_id,p_branch_id,d,greatest(p_start,d),least(next_month,d+7));
   allslots:=allslots||(work->'slots');missing:=missing||(work->'missing');carried:=carried+coalesce((work->>'already')::int,0);
   d:=d+7;
  end loop;
  return jsonb_build_object('version',rev,'time_zone',zone,'already',carried,'slots',allslots,'missing',missing,'mode',p_mode);
 end if;

 -- A rolling month repeats one reviewed, complete weekday pattern; not a fresh allocation each month.
 d:=greatest(date_trunc('week',p_start+6)::date,case when extract(isodow from t)=1 then t else date_trunc('week',t)::date+7 end);
 if d+7>next_month then raise exception 'Choose a month with a full upcoming week for the rolling pattern' using errcode='P0006';end if;
 work:=schools_private.preview_auto_timetable(p_school_id,p_branch_id,d);
 with newslots as (
  select x.class_id,x.subject_id,x.teacher_user_id,x.room,x.begins_at,x.ends_at from jsonb_to_recordset(work->'slots')
   x(class_id uuid,subject_id uuid,teacher_user_id uuid,room text,begins_at timestamptz,ends_at timestamptz)
 ), prior as (
  select l.class_id,l.subject_id,l.teacher_user_id,l.room,l.begins_at,l.ends_at
  from public.school_lessons l join jsonb_to_recordset(config->'requirements') r(class_id uuid,subject_id uuid)
    on (r.class_id,r.subject_id)=(l.class_id,l.subject_id)
  where l.school_id=p_school_id and l.branch_id=p_branch_id and l.begins_at>=(d::timestamp at time zone zone) and l.begins_at<((d+7)::timestamp at time zone zone)
    and (l.begins_at at time zone zone)::date=(l.ends_at at time zone zone)::date
    and exists(select from jsonb_to_recordset(config->'qualifications') z(class_id uuid,subject_id uuid,teacher_user_id uuid)
         where (z.class_id,z.subject_id,z.teacher_user_id)=(l.class_id,l.subject_id,l.teacher_user_id))
    and exists(select from public.school_timetable_rooms r where r.school_id=p_school_id and r.branch_id=p_branch_id and r.room_key=l.room and r.available)
    and not schools_private.period_hits_break(config,l.begins_at,l.ends_at,zone)
 ), combined as (
  select *,row_number() over(partition by class_id,subject_id order by begins_at,teacher_user_id) rn from (select * from newslots union select * from prior) q
 ), pattern as (
  select n.class_id,n.subject_id,n.teacher_user_id,n.room,extract(isodow from n.begins_at at time zone zone)::int as weekday,
   (n.begins_at at time zone zone)::time as starts,(n.ends_at at time zone zone)::time as ends
  from combined n join jsonb_to_recordset(config->'requirements') q(class_id uuid,subject_id uuid,periods int)
  on (n.class_id,n.subject_id)=(q.class_id,q.subject_id) and n.rn<=q.periods
 )
 select coalesce(jsonb_agg(to_jsonb(p) order by weekday,starts,class_id,subject_id),'[]') into tpl from pattern p;
 if jsonb_array_length(tpl)=0 then return jsonb_build_object('version',rev,'time_zone',zone,'already',0,'slots','[]'::jsonb,'missing',work->'missing','mode',p_mode,'pattern',tpl);end if;
 work:=schools_private.repeat_timetable_month(p_school_id,p_branch_id,p_start,tpl)||jsonb_build_object('template_missing',work->'missing');
 return work||jsonb_build_object('version',rev,'time_zone',zone,'mode',p_mode,'pattern',tpl,'pattern_week',d);
end $$;

create or replace function schools_private.timetable_draft_checkout(p_school_id uuid,p_branch_id uuid,p_action text,p_revision integer default null,p_input jsonb default '{}'::jsonb)
returns jsonb language plpgsql security definer set search_path to '' as $$
declare old public.school_timetable_drafts%rowtype; payload jsonb; cfg jsonb; cfg_version int; zone text; mode text; start_on date; limit_on date;
 entries jsonb; normalized jsonb; invalid int; entry_count int; n int; sunday date:=date '2030-01-06'; original_missing jsonb; draft_key uuid;
begin
 if not coalesce(schools_private.planner_allowed(p_school_id),false) or not exists(select from public.school_branches b where b.school_id=p_school_id and b.id=p_branch_id) then
  raise exception 'Branch timetable unavailable' using errcode='42501';end if;
 if p_action='read' then
  select * into old from public.school_timetable_drafts where school_id=p_school_id and branch_id=p_branch_id;
  return case when not found then null else jsonb_build_object('revision',old.revision,'draft_id',old.draft_id,'mode',old.mode,'start',old.start_on,'draft',old.body,'updated_at',old.updated_at) end;
 end if;
 if p_action not in ('generate','save','publish') or p_action is null or jsonb_typeof(p_input) is distinct from 'object' or pg_column_size(p_input)>2000000 then
  raise exception 'Invalid draft request' using errcode='22023';end if;
 perform pg_advisory_xact_lock(hashtextextended(p_school_id::text,8141));
 select * into old from public.school_timetable_drafts where school_id=p_school_id and branch_id=p_branch_id;
 if coalesce(old.revision,0) is distinct from p_revision or (old.draft_id is not null and old.draft_id::text is distinct from p_input->>'draft_id') then raise exception 'This draft changed. Reopen it before continuing.' using errcode='40001';end if;
 if p_action='generate' then
  mode:=p_input->>'mode';start_on:=(p_input->>'start')::date;
  payload:=schools_private.preview_timetable_period(p_school_id,p_branch_id,mode,start_on);
  draft_key:=gen_random_uuid();
  insert into public.school_timetable_drafts(school_id,branch_id,revision,draft_id,mode,start_on,body,updated_at)
  values(p_school_id,p_branch_id,coalesce(old.revision,0)+1,draft_key,mode,start_on,payload,statement_timestamp())
  on conflict(school_id,branch_id) do update set revision=excluded.revision,draft_id=excluded.draft_id,mode=excluded.mode,start_on=excluded.start_on,body=excluded.body,updated_at=excluded.updated_at;
  return jsonb_build_object('revision',coalesce(old.revision,0)+1,'draft_id',draft_key,'mode',mode,'start',start_on,'draft',payload);
 end if;
 if old.revision is null then raise exception 'Generate a draft first' using errcode='22023';end if;
 mode:=old.mode;start_on:=old.start_on;limit_on:=case when mode='weekly' then start_on+7 else (start_on+interval '1 month')::date end;
 select schools_private.canonical_timetable_config(p_school_id,p_branch_id,p.config),p.version into cfg,cfg_version from public.school_timetable_plans p where p.school_id=p_school_id and p.branch_id=p_branch_id;
 zone:=schools_private.planning_zone(p_school_id);
 if cfg_version is distinct from (old.body->>'version')::int or zone is distinct from old.body->>'time_zone' then
  raise exception 'Settings have changed; generate a new draft.' using errcode='40001';end if;
 entries:=case when p_action='save' then p_input->'entries' when mode='rolling' then old.body->'pattern' else old.body->'slots' end;
 if jsonb_typeof(entries) is distinct from 'array' or jsonb_array_length(entries)>2100 or (mode='rolling' and jsonb_array_length(entries)>350) then
  raise exception 'Invalid draft periods' using errcode='22023';end if;
 if p_action='publish' and jsonb_array_length(entries)=0 then raise exception 'No periods to publish' using errcode='22023';end if;

 with raw as materialized (
  select r.*, e.ord from jsonb_array_elements(entries) with ordinality as e(item,ord)
   cross join lateral jsonb_to_record(e.item) as r(class_id uuid,subject_id uuid,teacher_user_id uuid,room text,begins_at timestamptz,ends_at timestamptz,weekday int,starts time,ends time)
 ), resolved as materialized (
  select a.*, c.name class_name, s.name subject_name, coalesce(sd.display_name,'Teacher') teacher_name,
   case when mode='rolling' then sunday+a.weekday else (a.begins_at at time zone zone)::date end as period_day,
   case when mode='rolling' then a.starts else (a.begins_at at time zone zone)::time end start_time,
   case when mode='rolling' then a.ends else (a.ends_at at time zone zone)::time end end_time,
   exists(select from jsonb_to_recordset(cfg->'qualifications') z(class_id uuid,subject_id uuid,teacher_user_id uuid)
   where (z.class_id,z.subject_id,z.teacher_user_id)=(a.class_id,a.subject_id,a.teacher_user_id)) eligible,
   r.available, m.active
  from raw a
  left join public.school_classes c on c.school_id=p_school_id and c.branch_id=p_branch_id and c.id=a.class_id
  left join public.school_class_subjects cs on cs.school_id=p_school_id and cs.class_id=c.id and cs.subject_id=a.subject_id
  left join public.school_subjects s on s.school_id=p_school_id and s.id=cs.subject_id
  left join public.school_staff_directory sd on sd.school_id=p_school_id and sd.user_id=a.teacher_user_id
  left join public.school_timetable_rooms r on r.school_id=p_school_id and r.branch_id=p_branch_id and r.room_key=lower(btrim(a.room))
  left join public.school_memberships m on m.school_id=p_school_id and m.user_id=a.teacher_user_id and m.role='teacher'
 ), valid as materialized (
  select a.*,
   (a.class_name is not null and a.subject_name is not null and a.eligible and a.available is true and a.active is true
    and a.start_time>=(cfg->>'start')::time and a.end_time<=(cfg->>'end')::time and a.end_time>a.start_time
    and (cfg->>'break_start' is null or a.start_time>=(cfg->>'break_end')::time or a.end_time<=(cfg->>'break_start')::time)
    and extract(isodow from a.period_day)::int in(select value::int from jsonb_array_elements_text(cfg->'days'))
    and (case when mode='rolling' then a.weekday between 1 and 7
      else a.period_day>=start_on and a.period_day<limit_on and a.begins_at>=statement_timestamp() and a.ends_at>a.begins_at
       and (a.ends_at at time zone zone)::date=a.period_day end)) as acceptable
  from resolved a
 )
 select count(*),count(*) filter(where a.acceptable is not true
   or exists(select from valid b where b.ord<a.ord and b.period_day=a.period_day
    and (b.class_id=a.class_id or b.teacher_user_id=a.teacher_user_id or lower(btrim(b.room))=lower(btrim(a.room)))
    and b.start_time<a.end_time and a.start_time<b.end_time)
   or (mode<>'rolling' and exists(select from public.school_lessons l where l.school_id=p_school_id
    and (l.class_id=a.class_id or l.teacher_user_id=a.teacher_user_id or (l.branch_id=p_branch_id and l.room=lower(btrim(a.room))))
    and l.begins_at<a.ends_at and a.begins_at<l.ends_at))),
  coalesce(jsonb_agg(case when mode='rolling' then
   jsonb_build_object('class_id',a.class_id,'subject_id',a.subject_id,'teacher_user_id',a.teacher_user_id,'room',lower(btrim(a.room)),
    'weekday',a.weekday,'starts',a.start_time,'ends',a.end_time,'class_name',a.class_name,'subject_name',a.subject_name,'teacher_name',a.teacher_name)
   else jsonb_build_object('class_id',a.class_id,'subject_id',a.subject_id,'teacher_user_id',a.teacher_user_id,'room',lower(btrim(a.room)),
    'begins_at',a.begins_at,'ends_at',a.ends_at,'class_name',a.class_name,'subject_name',a.subject_name,'teacher_name',a.teacher_name,
    'branch_id',p_branch_id,'weekday',extract(isodow from a.period_day)::int) end order by a.ord),'[]')
 into entry_count,invalid,normalized from valid a;
 if invalid>0 then raise exception 'One or more periods clash, use an unavailable teacher or room, or fall outside teaching time.' using errcode='P0007';end if;

 if mode='rolling' then
  payload:=schools_private.repeat_timetable_month(p_school_id,p_branch_id,start_on,normalized)
    ||jsonb_build_object('version',cfg_version,'time_zone',zone,'mode','rolling','pattern',normalized,
      'template_missing',coalesce(old.body->'template_missing','[]'::jsonb),'pattern_week',old.body->'pattern_week');
 else
  payload:=old.body||jsonb_build_object('slots',normalized);
 end if;

 if p_action='save' then
  update public.school_timetable_drafts set revision=old.revision+1,body=payload,updated_at=statement_timestamp()
  where school_id=p_school_id and branch_id=p_branch_id;
  return jsonb_build_object('revision',old.revision+1,'draft_id',old.draft_id,'mode',mode,'start',start_on,'draft',payload);
 end if;
 if mode='rolling' then
  if old.body->'slots' is distinct from payload->'slots' or old.body->'missing' is distinct from payload->'missing' then
   raise exception 'Dates changed since review. Save the draft and review the new dates before publishing.' using errcode='40001';end if;
  if to_regclass('cron.job') is null or exists(select from public.school_rolling_timetables where school_id=p_school_id and branch_id=p_branch_id and active) then
   raise exception 'Stop the existing rolling timetable before publishing another.' using errcode='P0006';end if;
 end if;
 if jsonb_array_length(payload->'slots')=0 then raise exception 'No new periods to publish' using errcode='22023';end if;
 n:=schools_private.insert_period_plan(p_school_id,payload->'slots');
 if mode='rolling' then
  insert into public.school_rolling_timetables(school_id,branch_id,pattern,next_month,actor_id,last_month,last_added,active)
  values(p_school_id,p_branch_id,normalized,(start_on+interval '1 month')::date,auth.uid(),start_on,n,true)
  on conflict(school_id,branch_id) do update set pattern=excluded.pattern,next_month=excluded.next_month,actor_id=excluded.actor_id,
   last_month=excluded.last_month,last_added=excluded.last_added,active=true,last_skipped=0,last_note=null,checked_at=null;
 end if;
 delete from public.school_timetable_drafts where school_id=p_school_id and branch_id=p_branch_id;
 return jsonb_build_object('published',n,'rolling',mode='rolling');
end $$;


-- Read assignments for the existing timetable managers' one-off lesson picker.
create policy teacher_subject_academic_read on public.school_teacher_subjects for select to authenticated
 using (schools_private.academic_lead(school_id));
commit;
