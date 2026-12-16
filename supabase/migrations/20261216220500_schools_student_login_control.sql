begin;

-- A school can suspend the pupil's role without deleting their student record,
-- unlinking their account, disabling authentication, or touching other roles.
create function schools_private.student_login_control(p_school_id uuid,p_student_id uuid,p_enabled boolean,
 p_expected_enabled boolean,p_expected_revision text)
returns jsonb language plpgsql security definer set search_path='' as $$
declare linked_user uuid; enabled boolean; rev text;
begin
 if not coalesce(schools_private.has_role(p_school_id,array['owner','administrator']::public.school_role[]),false) then
  raise exception 'School administrator authorization required' using errcode='42501';
 end if;
 if p_enabled is null then
  select s.user_id into linked_user from public.school_students s where s.school_id=p_school_id and s.id=p_student_id;
 else
  select s.user_id into linked_user from public.school_students s where s.school_id=p_school_id and s.id=p_student_id for update;
 end if;
 if not found then raise exception 'Student profile not available' using errcode='42501';end if;
 if linked_user is null then
  if p_enabled is not null then raise exception 'No student login is linked' using errcode='22023';end if;
  return jsonb_build_object('linked',false,'enabled',null,'revision',null);
 end if;
 if p_enabled is null then
  select m.active into enabled from public.school_memberships m where m.school_id=p_school_id and m.user_id=linked_user and m.role='student';
 else
  select m.active into enabled from public.school_memberships m where m.school_id=p_school_id and m.user_id=linked_user and m.role='student' for update;
 end if;
 enabled:=coalesce(enabled,false);
 rev:=md5(p_school_id::text||'/'||p_student_id::text||'/'||linked_user::text||'/'||enabled::text);
 if p_enabled is not null then
  if enabled is distinct from p_expected_enabled or rev is distinct from p_expected_revision then
   raise exception 'Student login changed. Reload the profile before trying again.' using errcode='40001';
  end if;
  if p_enabled is distinct from enabled then
   insert into public.school_memberships as m(school_id,user_id,role,active) values(p_school_id,linked_user,'student',p_enabled)
   on conflict(school_id,user_id,role) do update set active=excluded.active where m.active=p_expected_enabled;
   if not found then raise exception 'Student login changed. Reload the profile before trying again.' using errcode='40001';end if;
   insert into schools_private.audit_log(school_id,actor_id,action,target_id,subject_user_id)
   values(p_school_id,auth.uid(),case when p_enabled then 'student_login.activated' else 'student_login.deactivated' end,p_student_id,linked_user);
   enabled:=p_enabled;
   rev:=md5(p_school_id::text||'/'||p_student_id::text||'/'||linked_user::text||'/'||enabled::text);
  end if;
 end if;
 return jsonb_build_object('linked',true,'enabled',enabled,'revision',rev);
end $$;

revoke all on function schools_private.student_login_control(uuid,uuid,boolean,boolean,text) from public,anon,authenticated;
grant execute on function schools_private.student_login_control(uuid,uuid,boolean,boolean,text) to authenticated;
create function public.schools_student_login_control(p_school_id uuid,p_student_id uuid,p_enabled boolean default null,
 p_expected_enabled boolean default null,p_expected_revision text default null)
returns jsonb language sql security invoker set search_path='' as $$
 select schools_private.student_login_control(p_school_id,p_student_id,p_enabled,p_expected_enabled,p_expected_revision)
$$;
revoke all on function public.schools_student_login_control(uuid,uuid,boolean,boolean,text) from public,anon,authenticated;
grant execute on function public.schools_student_login_control(uuid,uuid,boolean,boolean,text) to authenticated;

commit;
