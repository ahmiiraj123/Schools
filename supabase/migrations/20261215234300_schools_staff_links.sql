begin;
alter table schools_private.audit_log add column subject_user_id uuid;
create function schools_private.require_link_actor(p_school_id uuid,p_user_id uuid,p_role public.school_role,p_active boolean)
returns void language plpgsql set search_path='' as $$
begin
 perform schools_private.require_staff(p_school_id,false);
 if p_user_id is null or p_active is null then raise exception 'User and link action required'; end if;
 if p_active then
  perform 1 from public.school_memberships m where m.school_id=p_school_id and m.user_id=p_user_id and m.role=p_role and m.active for share;
  if not found then raise exception 'Active matching school membership required' using errcode='42501'; end if;
 end if;
end;
$$;
revoke all on function schools_private.require_link_actor(uuid,uuid,public.school_role,boolean) from public,anon,authenticated;

create function schools_private.set_teacher_assignment(p_school_id uuid,p_class_id uuid,p_user_id uuid,p_active boolean) returns void
language plpgsql volatile security definer set search_path='' as $$
begin
 perform schools_private.require_link_actor(p_school_id,p_user_id,'teacher',p_active);
 if not exists(select 1 from public.school_classes where school_id=p_school_id and id=p_class_id) then raise exception 'Class not available'; end if;
if p_active then
 insert into schools_private.teacher_classes values(p_school_id,p_class_id,p_user_id) on conflict do nothing;
else
 delete from schools_private.teacher_classes where school_id=p_school_id and class_id=p_class_id and teacher_user_id=p_user_id;
end if;
 if not found then raise exception 'Link unchanged or not available'; end if;
 insert into schools_private.audit_log(school_id,actor_id,action,target_id,subject_user_id)
 values(p_school_id,auth.uid(),'set_teacher_assignment.'||case when p_active then 'link' else 'unlink' end,p_class_id,p_user_id);
end;
$$;
create function public.schools_set_teacher_assignment(p_school_id uuid,p_class_id uuid,p_user_id uuid,p_active boolean) returns void
language sql volatile security invoker set search_path='' as $$
 select schools_private.set_teacher_assignment(p_school_id,p_class_id,p_user_id,p_active);
$$;
revoke all on function schools_private.set_teacher_assignment(uuid,uuid,uuid,boolean),public.schools_set_teacher_assignment(uuid,uuid,uuid,boolean) from public,anon,authenticated;
grant execute on function schools_private.set_teacher_assignment(uuid,uuid,uuid,boolean),public.schools_set_teacher_assignment(uuid,uuid,uuid,boolean) to authenticated;

create function schools_private.set_guardian_link(p_school_id uuid,p_student_id uuid,p_user_id uuid,p_active boolean) returns void
language plpgsql volatile security definer set search_path='' as $$
begin
 perform schools_private.require_link_actor(p_school_id,p_user_id,'parent',p_active);
 if not exists(select 1 from public.school_students where school_id=p_school_id and id=p_student_id) then raise exception 'Student not available'; end if;
if p_active then
 insert into schools_private.guardians(school_id,student_id,guardian_user_id,verified_at) values(p_school_id,p_student_id,p_user_id,now()) on conflict do nothing;
else
 delete from schools_private.guardians where school_id=p_school_id and student_id=p_student_id and guardian_user_id=p_user_id;
end if;
 if not found then raise exception 'Link unchanged or not available'; end if;
 insert into schools_private.audit_log(school_id,actor_id,action,target_id,subject_user_id)
 values(p_school_id,auth.uid(),'set_guardian_link.'||case when p_active then 'link' else 'unlink' end,p_student_id,p_user_id);
end;
$$;
create function public.schools_set_guardian_link(p_school_id uuid,p_student_id uuid,p_user_id uuid,p_active boolean) returns void
language sql volatile security invoker set search_path='' as $$
 select schools_private.set_guardian_link(p_school_id,p_student_id,p_user_id,p_active);
$$;
revoke all on function schools_private.set_guardian_link(uuid,uuid,uuid,boolean),public.schools_set_guardian_link(uuid,uuid,uuid,boolean) from public,anon,authenticated;
grant execute on function schools_private.set_guardian_link(uuid,uuid,uuid,boolean),public.schools_set_guardian_link(uuid,uuid,uuid,boolean) to authenticated;

create function schools_private.set_student_account(p_school_id uuid,p_student_id uuid,p_user_id uuid,p_active boolean) returns void
language plpgsql volatile security definer set search_path='' as $$
begin
 perform schools_private.require_link_actor(p_school_id,p_user_id,'student',p_active);
 if p_active then
 update public.school_students set user_id=p_user_id where school_id=p_school_id and id=p_student_id and user_id is null;
else
 update public.school_students set user_id=null where school_id=p_school_id and id=p_student_id and user_id=p_user_id;
end if;
 if not found then raise exception 'Link unchanged or not available'; end if;
 insert into schools_private.audit_log(school_id,actor_id,action,target_id,subject_user_id)
 values(p_school_id,auth.uid(),'set_student_account.'||case when p_active then 'link' else 'unlink' end,p_student_id,p_user_id);
end;
$$;
create function public.schools_set_student_account(p_school_id uuid,p_student_id uuid,p_user_id uuid,p_active boolean) returns void
language sql volatile security invoker set search_path='' as $$
 select schools_private.set_student_account(p_school_id,p_student_id,p_user_id,p_active);
$$;
revoke all on function schools_private.set_student_account(uuid,uuid,uuid,boolean),public.schools_set_student_account(uuid,uuid,uuid,boolean) from public,anon,authenticated;
grant execute on function schools_private.set_student_account(uuid,uuid,uuid,boolean),public.schools_set_student_account(uuid,uuid,uuid,boolean) to authenticated;

create function schools_private.class_teacher_links(p_school_id uuid,p_class_id uuid) returns table(user_id uuid, membership_active boolean)
language plpgsql stable security definer set search_path='' as $$
begin
 perform schools_private.require_staff(p_school_id,false);
 return query select t.teacher_user_id,coalesce(m.active,false) from schools_private.teacher_classes t
 left join public.school_memberships m on m.school_id=t.school_id and m.user_id=t.teacher_user_id and m.role='teacher'
 where t.school_id=p_school_id and t.class_id=p_class_id order by t.teacher_user_id;
end;
$$;
create function public.schools_class_teacher_links(p_school_id uuid,p_class_id uuid) returns table(user_id uuid, membership_active boolean)
language sql stable security invoker set search_path='' as $$
 select * from schools_private.class_teacher_links(p_school_id,p_class_id);
$$;
revoke all on function schools_private.class_teacher_links(uuid,uuid),public.schools_class_teacher_links(uuid,uuid) from public,anon,authenticated;
grant execute on function schools_private.class_teacher_links(uuid,uuid),public.schools_class_teacher_links(uuid,uuid) to authenticated;

create function schools_private.student_guardian_links(p_school_id uuid,p_student_id uuid) returns table(user_id uuid, membership_active boolean, verified_at timestamptz)
language plpgsql stable security definer set search_path='' as $$
begin
 perform schools_private.require_staff(p_school_id,false);
 return query select g.guardian_user_id,coalesce(m.active,false),g.verified_at from schools_private.guardians g
 left join public.school_memberships m on m.school_id=g.school_id and m.user_id=g.guardian_user_id and m.role='parent'
 where g.school_id=p_school_id and g.student_id=p_student_id order by g.guardian_user_id;
end;
$$;
create function public.schools_student_guardian_links(p_school_id uuid,p_student_id uuid) returns table(user_id uuid, membership_active boolean, verified_at timestamptz)
language sql stable security invoker set search_path='' as $$
 select * from schools_private.student_guardian_links(p_school_id,p_student_id);
$$;
revoke all on function schools_private.student_guardian_links(uuid,uuid),public.schools_student_guardian_links(uuid,uuid) from public,anon,authenticated;
grant execute on function schools_private.student_guardian_links(uuid,uuid),public.schools_student_guardian_links(uuid,uuid) to authenticated;
commit;
