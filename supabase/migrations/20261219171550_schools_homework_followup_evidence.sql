begin;
-- No backfill. Track only assignments inserted after this migration, to avoid
-- treating a legacy unpublish/republish as proof of a new assignment roster.
create table schools_private.student_homework_snapshot (
 school_id uuid not null,
 assignment_id uuid not null,
 class_id uuid not null,
 subject_id uuid not null,
 captured_at timestamptz,
 captured_due_at timestamptz,
 invalidated boolean not null default false,
 primary key(school_id,assignment_id),
 foreign key(school_id,assignment_id) references public.school_assignments(school_id,id) on delete cascade,
 check ((captured_at is null and captured_due_at is null) or
        (captured_at is not null and captured_due_at is not null and captured_due_at>captured_at))
);
create table schools_private.student_homework_roster (
 school_id uuid not null,
 assignment_id uuid not null,
 student_id uuid not null,
 student_user_id uuid not null references auth.users(id) on delete cascade,
 revoked boolean not null default false,
 primary key(school_id,assignment_id,student_id),
 foreign key(school_id,assignment_id) references schools_private.student_homework_snapshot(school_id,assignment_id) on delete cascade,
 foreign key(school_id,student_id) references public.school_students(school_id,id) on delete cascade
);
create index student_homework_roster_pupil on schools_private.student_homework_roster(school_id,student_id) where not revoked;
create index student_homework_roster_account on schools_private.student_homework_roster(school_id,student_user_id) where not revoked;
create index student_homework_snapshot_window on schools_private.student_homework_snapshot(school_id,class_id,captured_due_at)
 where captured_at is not null and not invalidated;
alter table schools_private.student_homework_snapshot enable row level security;
alter table schools_private.student_homework_roster enable row level security;
revoke all on schools_private.student_homework_snapshot,schools_private.student_homework_roster from public,anon,authenticated,service_role;

create function schools_private.capture_student_homework_roster() returns trigger
language plpgsql security definer set search_path='' as $$
declare now_at timestamptz:=clock_timestamp(); snapshot schools_private.student_homework_snapshot%rowtype;
begin
 if tg_op='INSERT' then
  insert into schools_private.student_homework_snapshot(school_id,assignment_id,class_id,subject_id)
  values(new.school_id,new.id,new.class_id,new.subject_id);
 end if;
 select sn.* into snapshot from schools_private.student_homework_snapshot sn
 where sn.school_id=new.school_id and sn.assignment_id=new.id for update;
 if not found or snapshot.invalidated then return null; end if;
 if snapshot.captured_at is not null then
  -- No retroactive eligibility changes. Edited deadlines, a changed audience,
  -- cancellation, and republishing are too ambiguous to assert a missed task.
  if not new.published or new.submission_type<>'online'
   or (new.title,new.instructions) is distinct from (old.title,old.instructions)
   or (new.due_at,new.class_id,new.subject_id) is distinct from
      (snapshot.captured_due_at,snapshot.class_id,snapshot.subject_id) then
   update schools_private.student_homework_snapshot set invalidated=true
   where school_id=new.school_id and assignment_id=new.id;
  end if;
  return null;
 end if;
 if not new.published or (tg_op='UPDATE' and old.published) then return null; end if;
 if new.submission_type<>'online' or new.due_at is null or not isfinite(new.due_at) or new.due_at<=now_at then
  update schools_private.student_homework_snapshot set invalidated=true
  where school_id=new.school_id and assignment_id=new.id;
  return null;
 end if;
 update schools_private.student_homework_snapshot
 set captured_at=now_at,captured_due_at=new.due_at,class_id=new.class_id,subject_id=new.subject_id
 where school_id=new.school_id and assignment_id=new.id;
 insert into schools_private.student_homework_roster(school_id,assignment_id,student_id,student_user_id)
 select new.school_id,new.id,s.id,s.user_id
 from public.school_students s
 join public.school_memberships m on m.school_id=s.school_id and m.user_id=s.user_id and m.role='student' and m.active
 where s.school_id=new.school_id and s.class_id=new.class_id
 -- Serialize the snapshot with concurrent access/roster removal. An
 -- interrupted pupil is suppressed instead of put back on the frozen list.
 for share of s,m;
 return null;
end $$;
revoke all on function schools_private.capture_student_homework_roster() from public,anon,authenticated,service_role;
create trigger school_capture_student_homework_roster
 after insert or update of published,due_at,class_id,subject_id,submission_type,title,instructions on public.school_assignments
 for each row execute function schools_private.capture_student_homework_roster();

create function schools_private.revoke_student_homework_roster() returns trigger
language plpgsql security definer set search_path='' as $$
begin
 if tg_table_name='school_students' then
  if (old.class_id,old.user_id) is distinct from (new.class_id,new.user_id) then
   update schools_private.student_homework_roster set revoked=true
   where school_id=old.school_id and student_id=old.id and not revoked;
  end if;
 elsif old.active and old.role='student' then
  if tg_op='DELETE' or not new.active
   or (new.school_id,new.user_id,new.role) is distinct from (old.school_id,old.user_id,old.role) then
   update schools_private.student_homework_roster set revoked=true
   where school_id=old.school_id and student_user_id=old.user_id and not revoked;
  end if;
 end if;
 return null;
end $$;
revoke all on function schools_private.revoke_student_homework_roster() from public,anon,authenticated,service_role;
create trigger school_revoke_homework_roster_class after update of class_id,user_id on public.school_students
 for each row execute function schools_private.revoke_student_homework_roster();
create trigger school_revoke_homework_roster_account after update or delete on public.school_memberships
 for each row execute function schools_private.revoke_student_homework_roster();

alter table schools_private.student_followups
 drop constraint student_followups_evidence_days_check,
 alter column evidence_through drop not null,
 add column homework_evidence_ids uuid[] not null default '{}'::uuid[],
 add constraint student_followups_evidence_reason check (
  ((evidence_days=0 and evidence_through is null) or (evidence_days between 2 and 30 and evidence_through is not null))
  and (evidence_days>=2 or cardinality(homework_evidence_ids)>0)
 );
-- Do not expose assignment rows, answers, or scores to the queue. The
-- assignment UUIDs remain private and allow precise, per-subject case closure.
create function schools_private.student_followup_homework(t uuid,c uuid,p uuid default null)
returns table(student_id uuid,assignment_id uuid,subject_id uuid,due_at timestamptz)
language sql stable set search_path='' as $$
 select r.student_id,e.assignment_id,e.subject_id,e.captured_due_at
 from schools_private.student_homework_snapshot e
 join schools_private.student_homework_roster r on r.school_id=e.school_id and r.assignment_id=e.assignment_id and not r.revoked
 join public.school_assignments a on a.school_id=e.school_id and a.id=e.assignment_id
 join public.school_students s on s.school_id=e.school_id and s.id=r.student_id and s.class_id=c and s.user_id=r.student_user_id
 join public.school_memberships m on m.school_id=e.school_id and m.user_id=r.student_user_id and m.role='student' and m.active
 where e.school_id=t and e.class_id=c and (p is null or r.student_id=p)
  and not e.invalidated and e.captured_at is not null and a.published and a.submission_type='online'
  and a.class_id=e.class_id and a.subject_id=e.subject_id and a.due_at=e.captured_due_at
  and e.captured_due_at<statement_timestamp() and e.captured_due_at>=statement_timestamp()-interval '30 days'
  and not exists(select from public.school_assignment_submissions sub
   where sub.school_id=t and sub.assignment_id=r.assignment_id and sub.student_id=r.student_id)
$$;
create function schools_private.student_followup_homework_teacher(t uuid,c uuid,subject uuid,u uuid)
returns boolean language sql stable set search_path='' as $$
 select schools_private.student_followup_teacher(t,c,u)
 and not exists(select from schools_private.teacher_panel_preferences p
   where p.school_id=t and p.teacher_user_id=u and not('learning'=any(p.panels)))
 and exists(select from public.school_teacher_subjects ts
   where ts.school_id=t and ts.class_id=c and ts.subject_id=subject and ts.teacher_user_id=u)
$$;
revoke all on function schools_private.student_followup_homework(uuid,uuid,uuid),
 schools_private.student_followup_homework_teacher(uuid,uuid,uuid,uuid) from public,anon,authenticated,service_role;

-- A revoked subject or Learning grant also hides an old homework case.
create function schools_private.student_followup_can_see_homework_case(t uuid,c uuid,assignments uuid[],u uuid)
returns boolean language sql stable set search_path='' as $$
 select not exists(select from unnest(assignments) ids(id)
  left join schools_private.student_homework_snapshot e
    on e.school_id=t and e.class_id=c and e.assignment_id=ids.id
  where e.assignment_id is null or not schools_private.student_followup_homework_teacher(t,c,e.subject_id,u))
$$;
revoke all on function schools_private.student_followup_can_see_homework_case(uuid,uuid,uuid[],uuid) from public,anon,authenticated,service_role;

create or replace function public.schools_student_followup_workspace(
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
 ), homework as materialized (
  select h.*,not exists(select from schools_private.student_followups closed
   where closed.school_id=p_school_id and closed.class_id=p_class_id and closed.student_id=h.student_id
   and closed.resolved_at is not null and h.assignment_id=any(closed.homework_evidence_ids)) as is_new
  from schools_private.student_followup_homework(p_school_id,p_class_id) h
  where manager or schools_private.student_followup_homework_teacher(p_school_id,p_class_id,h.subject_id,actor)
 ), homework_totals as (
  select student_id,count(*)::integer as missing_count,count(*) filter(where is_new)::integer as new_count
  from homework group by student_id
 ), items as (
  select s.id,s.display_name,coalesce(a.absent_days,0) absent_days,a.latest_absence,
   coalesce(h.missing_count,0) missing_online_homework,coalesce(h.new_count,0) new_homework,
   f.id followup_id,f.homework_evidence_ids,f.evidence_days,f.assigned_to,f.created_at,f.resolved_at,f.outcome,d.display_name assignee_name,
   authz.can_see_case,
   (coalesce(a.absent_days,0)>=2 and (prior.last_absence is null or a.latest_absence>prior.last_absence)) as new_attendance
  from public.school_students s
  left join absences a on a.student_id=s.id
  left join homework_totals h on h.student_id=s.id
  left join lateral (
   select max(pr.evidence_through) last_absence from schools_private.student_followups pr
   where pr.school_id=p_school_id and pr.class_id=p_class_id and pr.student_id=s.id and pr.resolved_at is not null
  ) prior on true
  left join lateral (
   select x.* from schools_private.student_followups x
   where x.school_id=p_school_id and x.class_id=p_class_id and x.student_id=s.id
   order by x.created_at desc,x.id desc limit 1
  ) f on true
  left join public.school_staff_directory d on d.school_id=p_school_id and d.user_id=f.assigned_to
  cross join lateral (select manager or (f.assigned_to is not distinct from actor and
    schools_private.student_followup_can_see_homework_case(p_school_id,p_class_id,f.homework_evidence_ids,actor))
    as can_see_case) authz
  where s.school_id=p_school_id and s.class_id=p_class_id
    and (coalesce(a.absent_days,0)>=2 or coalesce(h.missing_count,0)>0 or (f.id is not null and authz.can_see_case
      and (f.resolved_at is null or f.resolved_at>=statement_timestamp()-interval '90 days')))
  order by lower(s.display_name),s.id offset p_offset limit 31
 ), indexed as (
  select i.*, row_number() over(order by lower(i.display_name),i.id) as n from items i
 )
 select jsonb_build_object(
  'assignees',assignees,'has_more',count(*)>30,
  'rows',coalesce(jsonb_agg(jsonb_build_object('student_id',i.id,'student_name',i.display_name,
   'absent_days',i.absent_days,'latest_absence',i.latest_absence,'missing_online_homework',i.missing_online_homework,
   'can_assign',(i.followup_id is null or i.resolved_at is not null) and (i.new_attendance or i.new_homework>0),
   'assignable_user_ids',coalesce((select jsonb_agg(x.value->>'user_id')
     from jsonb_array_elements(assignees) x
     where (x.value->>'user_id')::uuid=actor or not exists(select from homework e
       where e.student_id=i.id and e.is_new and not schools_private.student_followup_homework_teacher(
        p_school_id,p_class_id,e.subject_id,(x.value->>'user_id')::uuid))), '[]'::jsonb),
   'assigned_elsewhere',i.followup_id is not null and i.resolved_at is null and not i.can_see_case,
   'followup',case when i.followup_id is not null and i.can_see_case
    then jsonb_build_object('id',i.followup_id,'assignee',coalesce(i.assignee_name,case when i.assigned_to=actor then 'Me' else 'Staff account' end),
      'status',case when i.resolved_at is null then 'open' else 'resolved' end,
      'kind',case when cardinality(i.homework_evidence_ids)>0
       then case when i.evidence_days>0 then 'mixed' else 'homework' end else 'attendance' end,
      'created_at',i.created_at,'resolved_at',i.resolved_at,'outcome',i.outcome)
    else null end) order by i.n) filter(where i.n<=30),'[]'::jsonb))
 into page from indexed i;
 return page;
end $$;

create or replace function public.schools_student_followup_assign(
 p_school_id uuid,p_class_id uuid,p_student_id uuid,p_assignee_id uuid
) returns jsonb language plpgsql volatile security definer set search_path='' as $$
declare actor uuid:=auth.uid();
 manager boolean:=coalesce(schools_private.has_role(p_school_id,array['owner','principal','vice_principal','administrator']::public.school_role[]),false);
 e record; created uuid; open_homework uuid[]; unsupported_assignments boolean;
 absence_day date; absence_count integer:=0;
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
 if found and e.absent_days>=2 and not exists(select from schools_private.student_followups f where
   f.school_id=p_school_id and f.class_id=p_class_id and f.student_id=p_student_id and f.resolved_at is not null
   and f.evidence_through>=e.latest_absence) then
  absence_day:=e.latest_absence;
  absence_count:=e.absent_days;
 end if;
 select coalesce(array_agg(h.assignment_id order by h.assignment_id),'{}'::uuid[]),
  coalesce(bool_or(p_assignee_id<>actor and not schools_private.student_followup_homework_teacher(
   p_school_id,p_class_id,h.subject_id,p_assignee_id)),false)
 into open_homework,unsupported_assignments
 from schools_private.student_followup_homework(p_school_id,p_class_id,p_student_id) h
 where (manager or schools_private.student_followup_homework_teacher(p_school_id,p_class_id,h.subject_id,actor))
 and not exists(select from schools_private.student_followups f where
   f.school_id=p_school_id and f.class_id=p_class_id and f.student_id=p_student_id and f.resolved_at is not null
   and h.assignment_id=any(f.homework_evidence_ids));
 if unsupported_assignments then
  raise exception 'The selected assignee does not have access to all the homework subjects' using errcode='42501';
 end if;
 if absence_count=0 and cardinality(open_homework)=0 then
  raise exception 'No new attendance or online homework to follow up' using errcode='22023';
 end if;
 insert into schools_private.student_followups(school_id,class_id,student_id,assigned_to,created_by,
  evidence_days,evidence_through,homework_evidence_ids)
 values(p_school_id,p_class_id,p_student_id,p_assignee_id,actor,absence_count,absence_day,open_homework)
 returning id into created;
 insert into schools_private.audit_log(school_id,actor_id,action,target_id)
 values(p_school_id,actor,'student_followup.assigned',created);
 return jsonb_build_object('id',created,'assigned_to',p_assignee_id);
end $$;

create or replace function public.schools_student_followup_resolve(
 p_school_id uuid,p_followup_id uuid,p_outcome text
) returns jsonb language plpgsql volatile security definer set search_path='' as $$
declare actor uuid:=auth.uid();
 manager boolean:=coalesce(schools_private.has_role(p_school_id,array['owner','principal','vice_principal','administrator']::public.school_role[]),false);
 f schools_private.student_followups%rowtype;
begin
 select x.* into f from schools_private.student_followups x where x.school_id=p_school_id and x.id=p_followup_id;
 if actor is null or not found or not (manager or (f.assigned_to is not distinct from actor and schools_private.has_role(p_school_id,array['teacher']::public.school_role[]) and
  schools_private.student_followup_teacher(p_school_id,f.class_id,actor) and
  schools_private.student_followup_can_see_homework_case(p_school_id,f.class_id,f.homework_evidence_ids,actor))) then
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

commit;
