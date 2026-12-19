begin;
-- Follow-up outcomes are internal school records, not student/guardian feedback.
create table schools_private.student_followups (
 school_id uuid not null,
 id uuid not null default gen_random_uuid(),
 class_id uuid not null,
 student_id uuid not null,
 assigned_to uuid references auth.users(id) on delete set null,
 created_by uuid references auth.users(id) on delete set null,
 created_at timestamptz not null default statement_timestamp(),
 evidence_days integer not null check(evidence_days between 2 and 30),
 evidence_through date not null,
 resolved_by uuid references auth.users(id) on delete set null,
 resolved_at timestamptz,
 outcome text,
 primary key(school_id,id),
 foreign key(school_id,student_id) references public.school_students(school_id,id) on delete cascade,
 foreign key(school_id,class_id) references public.school_classes(school_id,id) on delete cascade,
 check ((resolved_at is null and outcome is null) or
        (resolved_at is not null and outcome is not null and char_length(btrim(outcome)) between 1 and 500))
);
alter table schools_private.student_followups enable row level security;
revoke all on table schools_private.student_followups from public,anon,authenticated,service_role;
create unique index student_followup_one_open on schools_private.student_followups(school_id,class_id,student_id)
 where resolved_at is null;
create index student_followups_by_class on schools_private.student_followups(school_id,class_id,student_id,created_at desc);

-- The caller checks the school/class before calling this private helper.
create function schools_private.student_followup_absences(
 t uuid,c uuid,only_student uuid default null
) returns table(student_id uuid,absent_days integer,latest_absence date)
language sql stable security invoker set search_path='' as $$
 with clock as (
  select statement_timestamp() as now_at,schools_private.planning_zone(t) as zone
 ), windowed as (
  select now_at,zone,((now_at at time zone zone)::date-29)::timestamp at time zone zone as starts_at
  from clock
 )
 select roster.student_id, count(distinct (l.begins_at at time zone w.zone)::date)::integer,
  max((l.begins_at at time zone w.zone)::date)
 from windowed w
 join public.school_lessons l on l.school_id=t and l.class_id=c and l.begins_at>=w.starts_at and l.ends_at<=w.now_at
 join schools_private.lesson_attendance_publications pub on pub.school_id=t and pub.lesson_id=l.id and pub.published_at<=w.now_at
 cross join lateral unnest(pub.pupil_ids) roster(student_id)
 join public.school_students s on s.school_id=t and s.class_id=c and s.id=roster.student_id
 left join schools_private.lesson_attendance m on m.school_id=t and m.lesson_id=l.id and m.student_id=roster.student_id
 where (only_student is null or roster.student_id=only_student)
 and schools_private.visible_register_status(t,l.id,roster.student_id,l.begins_at,m.status,m.teacher_draft,pub.published_at)='absent'
 group by roster.student_id
$$;
revoke all on function schools_private.student_followup_absences(uuid,uuid,uuid) from public,anon,authenticated,service_role;

-- Preserve the teacher's existing Attendance access, including explicit removal.
create function schools_private.student_followup_teacher(t uuid,c uuid,u uuid)
returns boolean language sql stable security invoker set search_path='' as $$
 select exists(select from public.school_memberships m
   where m.school_id=t and m.role='teacher' and m.active and m.user_id=u)
 and (c is null or exists(select from schools_private.current_teacher_classes l
   where l.school_id=t and l.class_id=c and l.teacher_user_id=u))
 and not exists(select from schools_private.teacher_panel_preferences p
   where p.school_id=t and p.teacher_user_id=u and not('attendance'=any(p.panels)))
$$;
revoke all on function schools_private.student_followup_teacher(uuid,uuid,uuid) from public,anon,authenticated,service_role;

create function public.schools_student_followup_workspace(
 p_school_id uuid,p_class_id uuid default null,p_branch_id uuid default null,p_offset integer default 0
) returns jsonb language plpgsql stable security definer set search_path='' as $$
declare actor uuid:=auth.uid();
 manager boolean:=coalesce(schools_private.has_role(p_school_id,array['owner','principal','vice_principal','administrator']::public.school_role[]),false);
 teacher boolean:=coalesce(schools_private.has_role(p_school_id,array['teacher']::public.school_role[]),false)
  and schools_private.student_followup_teacher(p_school_id,null,actor);
 page jsonb; assignees jsonb;
begin
 if actor is null or not (manager or teacher) then raise exception 'Student follow-ups are not available' using errcode='42501'; end if;
 if p_offset is null or not (p_offset between 0 and 30000) then raise exception 'Invalid page' using errcode='22023'; end if;
 if p_class_id is null then
  return jsonb_build_object('classes',coalesce((
   select jsonb_agg(jsonb_build_object('id',c.id,'name',c.name,'academic_year',c.academic_year) order by c.name,c.academic_year,c.id)
   from public.school_classes c where c.school_id=p_school_id
    and (p_branch_id is null or c.branch_id=p_branch_id)
    and (manager or exists(select from schools_private.current_teacher_classes link
      where link.school_id=p_school_id and link.class_id=c.id and link.teacher_user_id=actor))
  ),'[]'::jsonb));
 end if;
 if not exists(select from public.school_classes c where c.school_id=p_school_id and c.id=p_class_id
    and (p_branch_id is null or c.branch_id=p_branch_id))
 or not (manager or (schools_private.has_role(p_school_id,array['teacher']::public.school_role[]) and
  schools_private.student_followup_teacher(p_school_id,p_class_id,actor))) then
  raise exception 'Student follow-ups are not available' using errcode='42501';
 end if;
 select coalesce(jsonb_agg(jsonb_build_object('user_id',q.user_id,'name',q.name) order by q.name,q.user_id),'[]'::jsonb)
 into assignees from (
  select actor as user_id,'Me'::text as name
  union all
  select m.user_id,coalesce(nullif(btrim(d.display_name),''),'Assigned class teacher')
  from public.school_memberships m
  join schools_private.current_teacher_classes link on link.school_id=m.school_id and link.class_id=p_class_id and link.teacher_user_id=m.user_id
  left join public.school_staff_directory d on d.school_id=m.school_id and d.user_id=m.user_id
  where manager and m.school_id=p_school_id and m.role='teacher' and m.active and m.user_id<>actor
   and schools_private.student_followup_teacher(p_school_id,p_class_id,m.user_id)
 ) q;
 with absences as materialized (
  select * from schools_private.student_followup_absences(p_school_id,p_class_id)
 ), items as (
  select s.id,s.display_name,coalesce(a.absent_days,0) absent_days,a.latest_absence,
   f.id followup_id,f.assigned_to,f.created_at,f.resolved_at,f.outcome,d.display_name assignee_name,
   (coalesce(a.absent_days,0)>=2 and (f.id is null or (f.resolved_at is not null and a.latest_absence>f.evidence_through))) can_assign
  from public.school_students s
  left join absences a on a.student_id=s.id
  left join lateral (
   select x.* from schools_private.student_followups x
   where x.school_id=p_school_id and x.class_id=p_class_id and x.student_id=s.id
   order by x.created_at desc,x.id desc limit 1
  ) f on true
  left join public.school_staff_directory d on d.school_id=p_school_id and d.user_id=f.assigned_to
  where s.school_id=p_school_id and s.class_id=p_class_id
    and (coalesce(a.absent_days,0)>=2 or (f.id is not null and (manager or f.assigned_to=actor)
      and (f.resolved_at is null or f.resolved_at>=statement_timestamp()-interval '90 days')))
  order by lower(s.display_name),s.id offset p_offset limit 31
 ), indexed as (
  select i.*, row_number() over(order by lower(i.display_name),i.id) as n from items i
 )
 select jsonb_build_object(
  'assignees',assignees,'has_more',count(*)>30,
  'rows',coalesce(jsonb_agg(jsonb_build_object('student_id',i.id,'student_name',i.display_name,
   'absent_days',i.absent_days,'latest_absence',i.latest_absence,'can_assign',i.can_assign,
   'assigned_elsewhere',i.followup_id is not null and i.resolved_at is null and not(manager or i.assigned_to is not distinct from actor),
   'followup',case when i.followup_id is not null and (manager or i.assigned_to=actor)
    then jsonb_build_object('id',i.followup_id,'assignee',coalesce(i.assignee_name,case when i.assigned_to=actor then 'Me' else 'Staff account' end),
      'status',case when i.resolved_at is null then 'open' else 'resolved' end,
      'created_at',i.created_at,'resolved_at',i.resolved_at,'outcome',i.outcome)
    else null end) order by i.n) filter(where i.n<=30),'[]'::jsonb))
 into page from indexed i;
 return page;
end $$;

create function public.schools_student_followup_assign(
 p_school_id uuid,p_class_id uuid,p_student_id uuid,p_assignee_id uuid
) returns jsonb language plpgsql volatile security definer set search_path='' as $$
declare actor uuid:=auth.uid();
 manager boolean:=coalesce(schools_private.has_role(p_school_id,array['owner','principal','vice_principal','administrator']::public.school_role[]),false);
 e record; created uuid;
begin
 if actor is null or not (manager or (schools_private.has_role(p_school_id,array['teacher']::public.school_role[]) and
  schools_private.student_followup_teacher(p_school_id,p_class_id,actor)))
  or not exists(select from public.school_students s where s.school_id=p_school_id and s.class_id=p_class_id and s.id=p_student_id)
  or p_assignee_id is null or (p_assignee_id<>actor and (not manager or not schools_private.student_followup_teacher(p_school_id,p_class_id,p_assignee_id))) then
  raise exception 'Student follow-ups are not available' using errcode='42501';
 end if;
 -- Serialize assignment/closing for a pupil within the same class.
 perform 1 from public.school_students s where s.school_id=p_school_id and s.class_id=p_class_id and s.id=p_student_id for update;
 if not found then raise exception 'Student follow-ups are not available' using errcode='42501'; end if;
 select a.* into e from schools_private.student_followup_absences(p_school_id,p_class_id,p_student_id) a;
 if not found or e.absent_days<2 or exists(select from schools_private.student_followups f where
   f.school_id=p_school_id and f.class_id=p_class_id and f.student_id=p_student_id and f.resolved_at is not null
   and f.evidence_through>=e.latest_absence) then
  raise exception 'No new repeated absences to follow up' using errcode='22023';
 end if;
 insert into schools_private.student_followups(school_id,class_id,student_id,assigned_to,created_by,evidence_days,evidence_through)
 values(p_school_id,p_class_id,p_student_id,p_assignee_id,actor,e.absent_days,e.latest_absence)
 returning id into created;
 insert into schools_private.audit_log(school_id,actor_id,action,target_id)
 values(p_school_id,actor,'student_followup.assigned',created);
 return jsonb_build_object('id',created,'assigned_to',p_assignee_id);
end $$;

create function public.schools_student_followup_resolve(
 p_school_id uuid,p_followup_id uuid,p_outcome text
) returns jsonb language plpgsql volatile security definer set search_path='' as $$
declare actor uuid:=auth.uid();
 manager boolean:=coalesce(schools_private.has_role(p_school_id,array['owner','principal','vice_principal','administrator']::public.school_role[]),false);
 f schools_private.student_followups%rowtype;
begin
 select x.* into f from schools_private.student_followups x where x.school_id=p_school_id and x.id=p_followup_id;
 if actor is null or not found or not (manager or (f.assigned_to is not distinct from actor and schools_private.has_role(p_school_id,array['teacher']::public.school_role[]) and
  schools_private.student_followup_teacher(p_school_id,f.class_id,actor))) then
  raise exception 'Student follow-ups are not available' using errcode='42501';
 end if;
 perform 1 from public.school_students s where s.school_id=p_school_id and s.class_id=f.class_id and s.id=f.student_id for update;
 if not found then raise exception 'Student follow-ups are not available' using errcode='42501'; end if;
 if p_outcome is null or char_length(btrim(p_outcome)) not between 1 and 500 then
  raise exception 'Enter a brief outcome (1–500 characters)' using errcode='22023';
 end if;
 update schools_private.student_followups x set resolved_at=statement_timestamp(),resolved_by=actor,outcome=btrim(p_outcome)
 where x.school_id=p_school_id and x.id=p_followup_id and x.resolved_at is null;
 if not found then raise exception 'Follow-up is already closed' using errcode='22023'; end if;
 insert into schools_private.audit_log(school_id,actor_id,action,target_id)
 values(p_school_id,actor,'student_followup.resolved',p_followup_id);
 return jsonb_build_object('id',p_followup_id,'status','resolved');
end $$;

revoke all on function public.schools_student_followup_workspace(uuid,uuid,uuid,integer),
 public.schools_student_followup_assign(uuid,uuid,uuid,uuid),public.schools_student_followup_resolve(uuid,uuid,text)
 from public,anon,authenticated,service_role;
grant execute on function public.schools_student_followup_workspace(uuid,uuid,uuid,integer),
 public.schools_student_followup_assign(uuid,uuid,uuid,uuid),public.schools_student_followup_resolve(uuid,uuid,text) to authenticated;
commit;
