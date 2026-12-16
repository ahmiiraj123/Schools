begin;

alter table public.school_assignments add column scheduled_for timestamptz;
alter table public.school_assignments add constraint schools_assignment_valid_schedule check(
 scheduled_for is null or (not published and isfinite(scheduled_for) and due_at is not null and isfinite(due_at) and due_at>scheduled_for));
create index schools_assignment_release_queue on public.school_assignments(scheduled_for,school_id,id)
 where scheduled_for is not null and not published;

-- Apply scheduling invariants to direct REST mutations too. Canceling a queued
-- release is not an implicit side effect of a legacy draft PATCH.
create function schools_private.guard_assignment_release_time() returns trigger
language plpgsql set search_path='' as $$
declare now_at timestamptz:=clock_timestamp(); was_scheduled timestamptz;
begin
 if tg_op='UPDATE' then
  was_scheduled:=old.scheduled_for;
  if old.published and new.scheduled_for is not null then
   raise exception 'A published assignment cannot be scheduled again' using errcode='22023';end if;
  if was_scheduled is not null and new.scheduled_for is null and
   (not new.published or was_scheduled>now_at) then
   raise exception 'This assignment is queued and cannot be posted before its release time' using errcode='22023';end if;
 end if;
 if new.scheduled_for is not null and new.scheduled_for is distinct from was_scheduled
  and (not isfinite(new.scheduled_for) or new.scheduled_for<=now_at) then
  raise exception 'Schedule assignment release for a future time' using errcode='22023';end if;
 return new;
end $$;
revoke all on function schools_private.guard_assignment_release_time() from public,anon,authenticated;
create trigger schools_assignment_release_time_guard before insert or update of scheduled_for,published,due_at
 on public.school_assignments for each row execute function schools_private.guard_assignment_release_time();

-- Staff mutation remains available to existing academic leads. The teacher grant
-- comes only from the current canonical class-and-subject tuple.
create function schools_private.assignment_teacher(t uuid,c uuid,subj uuid)
returns boolean language sql stable security definer set search_path='' as $$
 select coalesce(schools_private.has_role(t,array['teacher']::public.school_role[]),false)
  and exists(select from public.school_teacher_subjects x
    where x.school_id=t and x.class_id=c and x.subject_id=subj and x.teacher_user_id=(select auth.uid()))
  and not exists(select from schools_private.teacher_panel_preferences p where p.school_id=t and p.teacher_user_id=(select auth.uid())
    and not ('learning'=any(p.panels)))
$$;
revoke all on function schools_private.assignment_teacher(uuid,uuid,uuid) from public,anon,authenticated;
grant execute on function schools_private.assignment_teacher(uuid,uuid,uuid) to authenticated;

alter policy academic_add on public.school_assignments with check (
 schools_private.academic_lead(school_id) or schools_private.assignment_teacher(school_id,class_id,subject_id));
alter policy academic_edit on public.school_assignments using (
 schools_private.academic_lead(school_id) or schools_private.assignment_teacher(school_id,class_id,subject_id))
 with check (schools_private.academic_lead(school_id) or schools_private.assignment_teacher(school_id,class_id,subject_id));
alter policy academic_read on public.school_assignments using (
 schools_private.academic_lead(school_id) or schools_private.assignment_teacher(school_id,class_id,subject_id)
 or (published and not schools_private.has_role(school_id,array['teacher']::public.school_role[])
     and schools_private.academic_read_class(school_id,class_id)));
alter policy feedback_add on public.school_assignment_feedback with check (
 exists(select from public.school_assignments a where a.school_id=school_assignment_feedback.school_id
  and a.class_id=school_assignment_feedback.class_id and a.id=school_assignment_feedback.assignment_id
  and a.published and schools_private.assignment_teacher(a.school_id,a.class_id,a.subject_id)));

create function schools_private.assignment_choices(p_school_id uuid,p_branch_id uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare lead boolean:=coalesce(schools_private.academic_lead(p_school_id),false);
begin
 if not lead and not coalesce(schools_private.has_role(p_school_id,array['teacher']::public.school_role[]),false) then
  raise exception 'Learning assignment access required' using errcode='42501';end if;
 if p_branch_id is not null and not exists(select from public.school_branches b where b.school_id=p_school_id and b.id=p_branch_id) then
  raise exception 'Class branch not available' using errcode='22023';end if;
 return (select coalesce(jsonb_agg(jsonb_build_object('class_id',c.id,'class_name',c.name,'subject_id',s.id,'subject_name',s.name)
  order by lower(c.name),c.id,lower(s.name),s.id),'[]'::jsonb)
 from public.school_class_subjects cs
 join public.school_classes c on c.school_id=cs.school_id and c.id=cs.class_id
 join public.school_subjects s on s.school_id=cs.school_id and s.id=cs.subject_id
 where cs.school_id=p_school_id and (p_branch_id is null or c.branch_id=p_branch_id)
  and (lead or schools_private.assignment_teacher(cs.school_id,cs.class_id,cs.subject_id)));
end $$;
create function public.schools_assignment_choices(p_school_id uuid,p_branch_id uuid default null)
returns jsonb language sql stable security invoker set search_path='' as $$
 select schools_private.assignment_choices(p_school_id,p_branch_id)
$$;
revoke all on function schools_private.assignment_choices(uuid,uuid),public.schools_assignment_choices(uuid,uuid) from public,anon,authenticated;
grant execute on function schools_private.assignment_choices(uuid,uuid),public.schools_assignment_choices(uuid,uuid) to authenticated;

create function public.schools_post_assignment(p_school_id uuid,p_class_id uuid,p_subject_id uuid,p_title text,p_instructions text,
 p_due_at timestamptz,p_schedule_at timestamptz default null,p_assignment_id uuid default null)
returns jsonb language plpgsql security invoker set search_path='' as $$
declare now_at timestamptz:=clock_timestamp(); saved public.school_assignments%rowtype;
begin
 if not (coalesce(schools_private.academic_lead(p_school_id),false) or schools_private.assignment_teacher(p_school_id,p_class_id,p_subject_id)) then
  raise exception 'Choose a class and subject you are assigned to' using errcode='42501'; end if;
 if not exists(select from public.school_class_subjects j where j.school_id=p_school_id and j.class_id=p_class_id and j.subject_id=p_subject_id) then
  raise exception 'Subject is not linked to this class' using errcode='22023';end if;
 if p_title is null or char_length(btrim(p_title)) not between 1 and 120
  or p_instructions is null or char_length(p_instructions)>6000 or p_due_at is null or not isfinite(p_due_at)
  or p_due_at<=now_at
  or (p_schedule_at is not null and (not isfinite(p_schedule_at) or p_schedule_at<=now_at or p_due_at<=p_schedule_at)) then
  raise exception 'Use a future deadline and schedule release before that deadline' using errcode='22023';end if;
 if p_assignment_id is null then
  insert into public.school_assignments(school_id,class_id,subject_id,title,instructions,due_at,published,scheduled_for)
  values(p_school_id,p_class_id,p_subject_id,btrim(p_title),p_instructions,p_due_at,p_schedule_at is null,p_schedule_at)
  returning * into saved;
 else
  update public.school_assignments set title=btrim(p_title),instructions=p_instructions,due_at=p_due_at,
   published=p_schedule_at is null,scheduled_for=p_schedule_at
  where school_id=p_school_id and id=p_assignment_id and class_id=p_class_id and subject_id=p_subject_id and not published
  returning * into saved;
 end if;
 if not found then raise exception 'Assignment draft not available' using errcode='42501';end if;
 return jsonb_build_object('id',saved.id,'published',saved.published,'scheduled_for',saved.scheduled_for);
end $$;
revoke all on function public.schools_post_assignment(uuid,uuid,uuid,text,text,timestamptz,timestamptz,uuid) from public,anon,authenticated;
grant execute on function public.schools_post_assignment(uuid,uuid,uuid,text,text,timestamptz,timestamptz,uuid) to authenticated;

-- Advance queued posts using the same published flag that protects the pupil
-- register and responses, without needing a signed-in browser or a new read bypass.
create function schools_private.publish_due_assignments()
returns integer language plpgsql security definer set search_path='' as $$
declare n integer;
begin
 with due as (
  select a.school_id,a.id from public.school_assignments a
  where not a.published and a.scheduled_for<=statement_timestamp()
   -- Background jobs have no auth.uid(). Mirror the workspace plan gate
   -- without requiring a user identity, and never publish for inactive schools.
   and exists(select from public.schools s where s.id=a.school_id and s.status='active')
   and (not exists(select from schools_private.membership_enforcement e where e.enabled)
    or exists(select from public.school_plan_assignments p where p.school_id=a.school_id and p.ended_at is null
     and p.starts_on<=schools_private.membership_today() and p.ends_on>schools_private.membership_today()))
   and exists(select from public.school_class_subjects j where j.school_id=a.school_id
    and j.class_id=a.class_id and j.subject_id=a.subject_id)
  order by a.scheduled_for,a.school_id,a.id limit 1000 for update skip locked
 )
 update public.school_assignments a set published=true,scheduled_for=null
 from due where a.school_id=due.school_id and a.id=due.id;
 get diagnostics n=row_count;
 return n;
end $$;
revoke all on function schools_private.publish_due_assignments() from public,anon,authenticated;

do $job$
begin
 if exists(select from pg_available_extensions where name='pg_cron') and current_setting('shared_preload_libraries',true) like '%pg_cron%' then
  create extension if not exists pg_cron;
  perform cron.schedule('schools-publish-due-assignments','* * * * *','select schools_private.publish_due_assignments()');
 end if;
end $job$;

commit;
