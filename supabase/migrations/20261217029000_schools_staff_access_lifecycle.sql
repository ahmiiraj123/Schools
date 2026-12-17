begin;

-- Only an owner may make these new changes; the existing activate/reactivate
-- policy is unchanged. Hold all matching inner-school membership rows.
create function schools_private.lock_staff_membership_target(t uuid,u uuid)
returns void language plpgsql security definer set search_path='' as $$
begin
 if t is null or u is null or auth.uid() is null or u=auth.uid()
   or not coalesce(schools_private.has_role(t,array['owner']::public.school_role[]),false)
 then raise exception 'Staff access change is not authorized.' using errcode='42501'; end if;
 perform 1 from auth.users where id=u for update;
 if not found then raise exception 'Staff access change is not authorized.' using errcode='42501'; end if;
 perform 1 from public.school_memberships where school_id=t and user_id=u order by role for update;
 if not found or exists(select from public.school_memberships where school_id=t and user_id=u and role='owner')
 then raise exception 'Staff access change is not authorized.' using errcode='42501'; end if;
end $$;
revoke all on function schools_private.lock_staff_membership_target(uuid,uuid) from public,anon,authenticated;

create function schools_private.change_staff_role(t uuid,u uuid,old_role public.school_role,new_role public.school_role)
returns boolean language plpgsql security definer set search_path='' as $$
begin
 perform schools_private.lock_staff_membership_target(t,u);
 if old_role is null or new_role is null or old_role in ('owner','student','parent')
   or new_role not in ('receptionist','accountant','hr_manager','teacher','librarian','transport_manager','driver','exam_officer','support_staff','nurse')
 then raise exception 'Staff access change is not authorized.' using errcode='42501'; end if;
 if old_role=new_role or not exists(select from public.school_memberships where school_id=t and user_id=u and role=old_role and active)
   or exists(select from public.school_memberships where school_id=t and user_id=u and role=new_role and active)
 then raise exception 'Choose a different role that is not already active and refresh the staff list.' using errcode='P0022'; end if;
 if old_role='teacher' and (
    exists(select from public.school_teacher_subjects where school_id=t and teacher_user_id=u)
    or exists(select from public.school_lessons where school_id=t and teacher_user_id=u and ends_at>statement_timestamp())
    or exists(select from schools_private.period_teacher_overrides where school_id=t and teacher_user_id=u and ends_at>statement_timestamp())
    or exists(select from public.school_rolling_timetables where school_id=t and active and strpos(lower(pattern::text),u::text)>0)
 ) then raise exception 'Reassign this teacher’s subjects and upcoming lessons or rolling timetable before changing the role.' using errcode='P0022'; end if;
 insert into public.school_memberships(school_id,user_id,role,active) values(t,u,new_role,true)
 on conflict(school_id,user_id,role) do update set active=true;
 update public.school_staff_directory set staff_role=new_role where school_id=t and user_id=u and staff_role=old_role;
 update public.school_memberships set active=false where school_id=t and user_id=u and role=old_role;
 perform schools_private.log_write(t,'membership.'||old_role::text||'.role_change_from',u);
 perform schools_private.log_write(t,'membership.'||new_role::text||'.role_change_to',u);
 return true;
end $$;

-- This is deliberately stricter than just guarding known tables with CASCADE
-- FKs: any known or future school-scoped UUID/JSON reference blocks removal.
-- Membership audit rows are never removed and simple access changes are not
-- treated as staff activity for an otherwise unused account.
create function schools_private.staff_membership_has_usage(t uuid,u uuid)
returns boolean language plpgsql security definer set search_path='' as $$
declare dependency record; seen boolean;
begin
 if exists(select from schools_private.audit_log a where a.school_id=t
  and (a.actor_id=u or (a.target_id=u and a.action not like 'membership.%'))) then return true; end if;
 for dependency in
  select n.nspname schema_name,c.relname table_name,
   string_agg(case when a.atttypid='uuid'::regtype then format('%I = $2',a.attname)
    else format('strpos(lower(%I::text),$2::text)>0',a.attname) end,' OR ') predicates
  from pg_catalog.pg_class c join pg_catalog.pg_namespace n on n.oid=c.relnamespace
  join pg_catalog.pg_attribute a on a.attrelid=c.oid
  where n.nspname in ('public','schools_private') and c.relkind in ('r','p')
    and not (n.nspname='public' and c.relname='school_memberships')
    and not (n.nspname='schools_private' and c.relname='audit_log')
    and a.attnum>0 and not a.attisdropped and a.attname<>'school_id'
    and a.atttypid in ('uuid'::regtype,'uuid[]'::regtype,'json'::regtype,'jsonb'::regtype)
    and exists(select from pg_catalog.pg_attribute scope where scope.attrelid=c.oid and scope.attname='school_id' and scope.atttypid='uuid'::regtype and not scope.attisdropped)
  group by n.nspname,c.relname
 loop
  execute format('select count(*)>2000 or count(*) filter (where %s)>0 from (select * from %I.%I where school_id=$1 limit 2001) scoped',dependency.predicates,dependency.schema_name,dependency.table_name) into seen using t,u;
  if seen then return true; end if;
 end loop;
 -- Refuse permanent removal if a future FK into memberships lives
 -- outside the schema/school scoping just checked.
 if exists(select from pg_catalog.pg_constraint con join pg_catalog.pg_class c on c.oid=con.conrelid
   join pg_catalog.pg_namespace n on n.oid=c.relnamespace
   where con.contype='f' and con.confrelid='public.school_memberships'::regclass
   and (n.nspname not in ('public','schools_private') or not exists(select from pg_catalog.pg_attribute a
    where a.attrelid=c.oid and a.attname='school_id' and a.atttypid='uuid'::regtype and not a.attisdropped)))
 then return true; end if;
 return false;
end $$;
revoke all on function schools_private.staff_membership_has_usage(uuid,uuid) from public,anon,authenticated;

create function schools_private.remove_unused_staff_membership(t uuid,u uuid,old_role public.school_role,confirm_text text)
returns boolean language plpgsql security definer set search_path='' as $$
begin
 perform schools_private.lock_staff_membership_target(t,u);
 if old_role is null or old_role in ('owner','student','parent') then
  raise exception 'Staff access change is not authorized.' using errcode='42501'; end if;
 if (select auth.jwt()->>'aal') is distinct from 'aal2' then
  raise exception 'Verify with your authenticator before permanently removing a school membership.' using errcode='P0023'; end if;
 if confirm_text is distinct from 'REMOVE' or not exists(select from public.school_memberships
    where school_id=t and user_id=u and role=old_role and not active)
 then raise exception 'Only an inactive membership can be removed. Type REMOVE to confirm.' using errcode='P0022'; end if;
 if schools_private.staff_membership_has_usage(t,u) then
  raise exception 'This account has school records or links, or could not be verified as unused. Keep the membership deactivated instead.' using errcode='P0021'; end if;
 delete from public.school_memberships where school_id=t and user_id=u and role=old_role and not active;
 if not found then raise exception 'The membership changed. Refresh the staff list.' using errcode='P0022'; end if;
 perform schools_private.log_write(t,'membership.'||old_role::text||'.remove_unused',u);
 return true;
end $$;

create function public.schools_change_staff_role(p_school_id uuid,p_user_id uuid,p_old_role public.school_role,p_new_role public.school_role)
returns boolean language sql security invoker set search_path='' as $$
 select schools_private.change_staff_role(p_school_id,p_user_id,p_old_role,p_new_role);
$$;
create function public.schools_remove_unused_staff_membership(p_school_id uuid,p_user_id uuid,p_role public.school_role,p_confirmation text)
returns boolean language sql security invoker set search_path='' as $$
 select schools_private.remove_unused_staff_membership(p_school_id,p_user_id,p_role,p_confirmation);
$$;
revoke all on function schools_private.change_staff_role(uuid,uuid,public.school_role,public.school_role),
 schools_private.remove_unused_staff_membership(uuid,uuid,public.school_role,text),
 public.schools_change_staff_role(uuid,uuid,public.school_role,public.school_role),
 public.schools_remove_unused_staff_membership(uuid,uuid,public.school_role,text) from public,anon,authenticated;
grant execute on function schools_private.change_staff_role(uuid,uuid,public.school_role,public.school_role),
 schools_private.remove_unused_staff_membership(uuid,uuid,public.school_role,text),
 public.schools_change_staff_role(uuid,uuid,public.school_role,public.school_role),
 public.schools_remove_unused_staff_membership(uuid,uuid,public.school_role,text) to authenticated;
notify pgrst,'reload schema';
commit;
