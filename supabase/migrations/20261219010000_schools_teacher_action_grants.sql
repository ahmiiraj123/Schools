-- Registry-backed action grants. No attendance/leave/paper endpoint changes here.
create table schools_private.teacher_action_registry (
 action_key text primary key check (action_key ~ '^[a-z][a-z0-9_]{1,79}$'),
 label text not null check (char_length(label) between 1 and 100),
 description text not null check (char_length(description) between 1 and 500),
 display_order integer not null default 100,
 enabled boolean not null default true
);
insert into schools_private.teacher_action_registry(action_key,label,description,display_order) values
 ('create_paper','Create Paper','Create exam paper drafts within the school’s allowed scope.',10),
 ('student_leave_decide','Approve or reject student leave','Decide eligible student leave requests within the allowed scope.',20),
 ('attendance_correct_locked','Correct locked attendance','Submit a reasoned correction within the allowed scope after an attendance register locks.',30);
alter table schools_private.teacher_action_registry enable row level security;
revoke all on table schools_private.teacher_action_registry from public,anon,authenticated,service_role;

create table schools_private.teacher_action_grants (
 school_id uuid not null,
 teacher_user_id uuid not null,
 membership_role public.school_role not null default 'teacher' check(membership_role='teacher'),
 action_key text not null references schools_private.teacher_action_registry(action_key) on delete cascade,
 granted_at timestamptz not null default statement_timestamp(),
 primary key(school_id,teacher_user_id,action_key),
 foreign key(school_id,teacher_user_id,membership_role)
  references public.school_memberships(school_id,user_id,role) on delete cascade
);
alter table schools_private.teacher_action_grants enable row level security;
revoke all on table schools_private.teacher_action_grants from public,anon,authenticated,service_role;

create table schools_private.teacher_action_grant_audit (
 id bigint generated always as identity primary key,
 school_id uuid not null,
 teacher_user_id uuid not null,
 actor_user_id uuid,
 action_key text not null,
 previous_allowed boolean not null,
 new_allowed boolean not null,
 source text not null check(source in ('owner','membership_removed')),
 changed_at timestamptz not null default statement_timestamp(),
 check(previous_allowed<>new_allowed)
);
alter table schools_private.teacher_action_grant_audit enable row level security;
revoke all on table schools_private.teacher_action_grant_audit from public,anon,authenticated,service_role;

-- Private helper for security-definer consumer RPCs. It never substitutes for
-- the caller's class/branch/record scoping, nor authorizes direct table writes.
create function schools_private.teacher_action_allowed(p_school_id uuid,p_action text) returns boolean
language sql stable security definer set search_path='' as $$
 select coalesce(schools_private.has_role(p_school_id,ARRAY['teacher']::public.school_role[]),false)
  and exists(select from schools_private.teacher_action_grants g
   join schools_private.teacher_action_registry a on a.action_key=g.action_key and a.enabled
   where g.school_id=p_school_id and g.teacher_user_id=(select auth.uid()) and g.action_key=p_action)
$$;
revoke all on function schools_private.teacher_action_allowed(uuid,text) from public,anon,authenticated,service_role;

-- Write-side authorization. Pin the active membership before touching any
-- consumer rows so a concurrent revoke/deactivation serializes with the write.
create function schools_private.lock_teacher_action_allowed(p_school_id uuid,p_action text) returns boolean
language plpgsql security definer set search_path='' as $$
begin
 if not coalesce(schools_private.has_role(p_school_id,ARRAY['teacher']::public.school_role[]),false) then return false;end if;
 perform 1 from public.school_memberships m
 where m.school_id=p_school_id and m.user_id=(select auth.uid()) and m.role='teacher' and m.active for share;
 if not found then return false;end if;
 perform 1 from schools_private.teacher_action_registry a where a.action_key=p_action and a.enabled for share;
 if not found then return false;end if;
 perform 1 from schools_private.teacher_action_grants g where g.school_id=p_school_id
  and g.teacher_user_id=(select auth.uid()) and g.action_key=p_action for key share;
 if not found then return false;end if;
 return schools_private.teacher_action_allowed(p_school_id,p_action);
end;
$$;
revoke all on function schools_private.lock_teacher_action_allowed(uuid,text) from public,anon,authenticated,service_role;

-- Remove prior grants when the active teacher membership is lost, so old
-- grants are not silently restored by a later reactivation. Changes are only
-- to the new grant/audit tables, never the existing staff roster or panels.
create function schools_private.teacher_actions_membership_removed() returns trigger
language plpgsql security definer set search_path='' as $$
declare lost_membership boolean:=false;
begin
 if old.role='teacher' and old.active then
  if tg_op='DELETE' then lost_membership:=true;
  else lost_membership:=new.active is distinct from true or new.role is distinct from old.role
    or new.user_id is distinct from old.user_id or new.school_id is distinct from old.school_id;
  end if;
  if lost_membership then
   with revoked as (
    delete from schools_private.teacher_action_grants g
    where g.school_id=old.school_id and g.teacher_user_id=old.user_id returning g.action_key
   )
   insert into schools_private.teacher_action_grant_audit(school_id,teacher_user_id,actor_user_id,action_key,previous_allowed,new_allowed,source)
   select old.school_id,old.user_id,(select auth.uid()),r.action_key,true,false,'membership_removed' from revoked r;
  end if;
 end if;
 if tg_op='DELETE' then return old;end if;
 return new;
end;
$$;
revoke all on function schools_private.teacher_actions_membership_removed() from public,anon,authenticated,service_role;
create trigger schools_teacher_actions_membership_removed
before update of active,role,user_id,school_id or delete on public.school_memberships
for each row execute function schools_private.teacher_actions_membership_removed();

create function public.schools_teacher_action_grants(
 p_school_id uuid,p_teacher_id uuid,p_action text default null,p_allowed boolean default null
) returns jsonb language plpgsql security definer set search_path='' as $$
declare previous boolean; affected integer; action_enabled boolean;
begin
 if not coalesce(schools_private.has_role(p_school_id,ARRAY['owner']::public.school_role[]),false) then
  raise exception 'Only the school owner can view teacher action grants' using errcode='42501';
 end if;
 if (p_action is null)<>(p_allowed is null) then
  raise exception 'Send both an action and its allowed state' using errcode='22023';
 end if;
 if p_action is null then
  perform 1 from public.school_memberships m where m.school_id=p_school_id and m.user_id=p_teacher_id and m.role='teacher' and m.active;
 else
  if p_teacher_id=(select auth.uid()) or coalesce(auth.jwt()->>'aal','')<>'aal2' then
   raise exception 'Verify your owner login before changing another teacher’s action grants' using errcode='42501';
  end if;
  perform 1 from public.school_memberships m where m.school_id=p_school_id and m.user_id=p_teacher_id and m.role='teacher' and m.active for update;
 end if;
 if not found then raise exception 'Active teacher in this school required' using errcode='42501';end if;
 if p_action is not null then
  select a.enabled into action_enabled from schools_private.teacher_action_registry a where a.action_key=p_action for share;
  if not found or p_allowed and not action_enabled then raise exception 'Unsupported teacher action' using errcode='22023';end if;
  select exists(select from schools_private.teacher_action_grants g
   where g.school_id=p_school_id and g.teacher_user_id=p_teacher_id and g.action_key=p_action) into previous;
  if previous is distinct from p_allowed then
   if p_allowed then
    insert into schools_private.teacher_action_grants(school_id,teacher_user_id,action_key)
    values(p_school_id,p_teacher_id,p_action) on conflict do nothing;
   else
    delete from schools_private.teacher_action_grants g
    where g.school_id=p_school_id and g.teacher_user_id=p_teacher_id and g.action_key=p_action;
   end if;
   get diagnostics affected=row_count;
   if affected=1 then
    insert into schools_private.teacher_action_grant_audit(school_id,teacher_user_id,actor_user_id,action_key,previous_allowed,new_allowed,source)
    values(p_school_id,p_teacher_id,(select auth.uid()),p_action,previous,p_allowed,'owner');
   end if;
  end if;
 end if;
 return jsonb_build_object('actions',(select coalesce(jsonb_agg(jsonb_build_object(
  'key',a.action_key,'label',a.label,'description',a.description,'allowed',g.action_key is not null
  ) order by a.display_order,a.action_key),'[]'::jsonb)
  from schools_private.teacher_action_registry a left join schools_private.teacher_action_grants g
   on g.action_key=a.action_key and g.school_id=p_school_id and g.teacher_user_id=p_teacher_id
  where a.enabled));
end;
$$;
revoke all on function public.schools_teacher_action_grants(uuid,uuid,text,boolean) from public,anon,authenticated,service_role;
grant execute on function public.schools_teacher_action_grants(uuid,uuid,text,boolean) to authenticated;

create function public.schools_my_teacher_actions(p_school_id uuid) returns jsonb
language sql stable security definer set search_path='' as $$
 select coalesce(jsonb_agg(a.action_key order by a.display_order,a.action_key),'[]'::jsonb)
 from schools_private.teacher_action_registry a
 where a.enabled and schools_private.teacher_action_allowed(p_school_id,a.action_key)
$$;
revoke all on function public.schools_my_teacher_actions(uuid) from public,anon,authenticated,service_role;
grant execute on function public.schools_my_teacher_actions(uuid) to authenticated;
