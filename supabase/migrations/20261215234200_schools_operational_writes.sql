begin;
create table schools_private.audit_log(
 id bigint generated always as identity primary key, school_id uuid not null references public.schools(id),
 actor_id uuid not null, action text not null, target_id uuid not null, occurred_at timestamptz not null default now());
create index school_audit_timeline on schools_private.audit_log(school_id,occurred_at desc);
alter table schools_private.audit_log enable row level security;
revoke all on schools_private.audit_log from public, anon, authenticated;

alter table public.school_branches add constraint branch_name_length check(length(trim(name)) between 1 and 120);
alter table public.school_classes add constraint class_name_length check(length(trim(name)) between 1 and 120 and length(trim(academic_year)) between 1 and 30);
alter table public.school_admissions add constraint applicant_name_length check(length(trim(applicant_name)) between 1 and 120);
alter table public.school_students add constraint student_fields_length check(length(trim(display_name)) between 1 and 120 and length(trim(student_number)) between 1 and 40);

create function schools_private.operator() returns boolean language sql stable security definer set search_path='' as $$
 select coalesce(auth.jwt()->>'aal','')='aal2' and exists(select 1 from schools_private.platform_operators where user_id=auth.uid());
$$;
create function schools_private.log_write(t uuid,a text, target uuid) returns void language sql set search_path='' as $$
 insert into schools_private.audit_log(school_id,actor_id,action,target_id) values(t,auth.uid(),a,target);
$$;
create function schools_private.require_staff(t uuid, include_reception boolean) returns void language plpgsql set search_path='' as $$
begin
 if not schools_private.has_role(t, array['owner','principal','vice_principal','administrator']::public.school_role[])
 and not (include_reception and schools_private.has_role(t,array['receptionist']::public.school_role[]))
 then raise exception 'School staff authorization required' using errcode='42501'; end if;
end;
$$;
revoke all on function schools_private.operator(),schools_private.log_write(uuid,text,uuid),schools_private.require_staff(uuid,boolean) from public, anon, authenticated;

create function schools_private.write_create_school(p_name text, p_slug text, p_owner_user_id uuid, p_branch_name text) returns uuid language plpgsql security definer set search_path='' as $$
declare t uuid; begin
 if not schools_private.operator() then raise exception 'Platform authorization required' using errcode='42501'; end if;
 insert into public.schools(name,slug,status) values (trim(p_name),lower(trim(p_slug)),'pending') returning id into t;
 insert into public.school_branches(school_id,name) values(t,trim(p_branch_name));
 insert into public.school_memberships values(t,p_owner_user_id,'owner',true);
 perform schools_private.log_write(t,'school.create',t); return t; end;
$$;
revoke all on function schools_private.write_create_school(text,text,uuid,text) from public,anon,authenticated;
grant execute on function schools_private.write_create_school(text,text,uuid,text) to authenticated;
create function public.schools_create_school(p_name text, p_slug text, p_owner_user_id uuid, p_branch_name text) returns uuid language sql security invoker set search_path='' as $$
 select schools_private.write_create_school(p_name,p_slug,p_owner_user_id,p_branch_name);
$$;
revoke all on function public.schools_create_school(text,text,uuid,text) from public,anon,authenticated;
grant execute on function public.schools_create_school(text,text,uuid,text) to authenticated;

create function schools_private.write_set_status(p_school_id uuid, p_status text) returns void language plpgsql security definer set search_path='' as $$
begin
 if not schools_private.operator() then raise exception 'Platform authorization required' using errcode='42501'; end if;
 update public.schools set status=p_status where id=p_school_id and status is distinct from p_status;
 if not found then raise exception 'School missing or status unchanged'; end if;
 perform schools_private.log_write(p_school_id,'school.status.'||p_status,p_school_id); end;
$$;
revoke all on function schools_private.write_set_status(uuid,text) from public,anon,authenticated;
grant execute on function schools_private.write_set_status(uuid,text) to authenticated;
create function public.schools_set_status(p_school_id uuid, p_status text) returns void language sql security invoker set search_path='' as $$
 select schools_private.write_set_status(p_school_id,p_status);
$$;
revoke all on function public.schools_set_status(uuid,text) from public,anon,authenticated;
grant execute on function public.schools_set_status(uuid,text) to authenticated;

create function schools_private.write_upsert_membership(p_school_id uuid, p_user_id uuid, p_role public.school_role, p_active boolean) returns void language plpgsql security definer set search_path='' as $$
begin
 if not schools_private.has_role(p_school_id,array['owner']::public.school_role[]) or p_role='owner' or p_active is null then raise exception 'Membership change not authorized' using errcode='42501'; end if;
 insert into public.school_memberships values(p_school_id,p_user_id,p_role,p_active) on conflict(school_id,user_id,role) do update set active=excluded.active where public.school_memberships.active is distinct from excluded.active;
 if not found then raise exception 'Membership unchanged'; end if;
 perform schools_private.log_write(p_school_id,'membership.'||p_role::text||case when p_active then '.activate' else '.deactivate' end,p_user_id); end;
$$;
revoke all on function schools_private.write_upsert_membership(uuid,uuid,public.school_role,boolean) from public,anon,authenticated;
grant execute on function schools_private.write_upsert_membership(uuid,uuid,public.school_role,boolean) to authenticated;
create function public.schools_upsert_membership(p_school_id uuid, p_user_id uuid, p_role public.school_role, p_active boolean) returns void language sql security invoker set search_path='' as $$
 select schools_private.write_upsert_membership(p_school_id,p_user_id,p_role,p_active);
$$;
revoke all on function public.schools_upsert_membership(uuid,uuid,public.school_role,boolean) from public,anon,authenticated;
grant execute on function public.schools_upsert_membership(uuid,uuid,public.school_role,boolean) to authenticated;

create function schools_private.write_save_class(p_school_id uuid,p_branch_id uuid,p_name text,p_academic_year text) returns uuid language plpgsql security definer set search_path='' as $$
declare t uuid; begin
 perform schools_private.require_staff(p_school_id,false);
 insert into public.school_classes(school_id,branch_id,name,academic_year) values(p_school_id,p_branch_id,trim(p_name),trim(p_academic_year)) returning id into t;
 perform schools_private.log_write(p_school_id,'class.create',t); return t; end;
$$;
revoke all on function schools_private.write_save_class(uuid,uuid,text,text) from public,anon,authenticated;
grant execute on function schools_private.write_save_class(uuid,uuid,text,text) to authenticated;
create function public.schools_save_class(p_school_id uuid,p_branch_id uuid,p_name text,p_academic_year text) returns uuid language sql security invoker set search_path='' as $$
 select schools_private.write_save_class(p_school_id,p_branch_id,p_name,p_academic_year);
$$;
revoke all on function public.schools_save_class(uuid,uuid,text,text) from public,anon,authenticated;
grant execute on function public.schools_save_class(uuid,uuid,text,text) to authenticated;

create function schools_private.write_save_admission(p_school_id uuid,p_branch_id uuid,p_applicant_name text,p_stage text,p_admission_id uuid default null) returns uuid language plpgsql security definer set search_path='' as $$
declare t uuid; before_stage text; begin
 perform schools_private.require_staff(p_school_id,true);
 if p_stage not in ('enquiry','applied','interview','approved','rejected') or p_stage is null then raise exception 'Unsupported admissions stage'; end if;
 if p_admission_id is null then
   if p_stage not in ('enquiry','applied') then raise exception 'Start with an enquiry or application'; end if;
   insert into public.school_admissions(school_id,branch_id,applicant_name,stage) values(p_school_id,p_branch_id,trim(p_applicant_name),p_stage) returning id into t;
 else
   select stage into before_stage from public.school_admissions where school_id=p_school_id and id=p_admission_id for update;
   if not found then raise exception 'Admission not available'; end if;
   if before_stage in ('enrolled','rejected') then raise exception 'Admission is closed'; end if;
   if before_stage is distinct from p_stage and not ((before_stage='enquiry' and p_stage in ('applied','rejected')) or (before_stage='applied' and p_stage in ('interview','approved','rejected')) or (before_stage='interview' and p_stage in ('approved','rejected')) or (before_stage='approved' and p_stage='rejected')) then raise exception 'Invalid admission transition'; end if;
   if p_stage in ('approved','rejected') then perform schools_private.require_staff(p_school_id,false); end if;
   update public.school_admissions set branch_id=p_branch_id, applicant_name=trim(p_applicant_name),stage=p_stage where school_id=p_school_id and id=p_admission_id
   and (branch_id,applicant_name,stage) is distinct from (p_branch_id,trim(p_applicant_name),p_stage) returning id into t;
   if not found then raise exception 'Admission unchanged'; end if;
 end if;
 perform schools_private.log_write(p_school_id,'admission.'||p_stage,t); return t; end;
$$;
revoke all on function schools_private.write_save_admission(uuid,uuid,text,text,uuid) from public,anon,authenticated;
grant execute on function schools_private.write_save_admission(uuid,uuid,text,text,uuid) to authenticated;
create function public.schools_save_admission(p_school_id uuid,p_branch_id uuid,p_applicant_name text,p_stage text,p_admission_id uuid default null) returns uuid language sql security invoker set search_path='' as $$
 select schools_private.write_save_admission(p_school_id,p_branch_id,p_applicant_name,p_stage,p_admission_id);
$$;
revoke all on function public.schools_save_admission(uuid,uuid,text,text,uuid) from public,anon,authenticated;
grant execute on function public.schools_save_admission(uuid,uuid,text,text,uuid) to authenticated;

create function schools_private.write_enroll_student(p_school_id uuid,p_class_id uuid,p_student_number text,p_display_name text,p_admission_id uuid default null) returns uuid language plpgsql security definer set search_path='' as $$
declare t uuid; b uuid; begin
 perform schools_private.require_staff(p_school_id,false);
 select branch_id into b from public.school_classes where school_id=p_school_id and id=p_class_id;
 if not found then raise exception 'Class not available'; end if;
 if p_admission_id is not null then
  update public.school_admissions set stage='enrolled' where school_id=p_school_id and id=p_admission_id and stage='approved' and branch_id=b;
  if not found then raise exception 'Approved admission in class branch required'; end if;
  perform schools_private.log_write(p_school_id,'admission.enrolled',p_admission_id);
 end if;
 insert into public.school_students(school_id,class_id,student_number,display_name) values(p_school_id,p_class_id,trim(p_student_number),trim(p_display_name)) returning id into t;
 perform schools_private.log_write(p_school_id,'student.enroll',t); return t; end;
$$;
revoke all on function schools_private.write_enroll_student(uuid,uuid,text,text,uuid) from public,anon,authenticated;
grant execute on function schools_private.write_enroll_student(uuid,uuid,text,text,uuid) to authenticated;
create function public.schools_enroll_student(p_school_id uuid,p_class_id uuid,p_student_number text,p_display_name text,p_admission_id uuid default null) returns uuid language sql security invoker set search_path='' as $$
 select schools_private.write_enroll_student(p_school_id,p_class_id,p_student_number,p_display_name,p_admission_id);
$$;
revoke all on function public.schools_enroll_student(uuid,uuid,text,text,uuid) from public,anon,authenticated;
grant execute on function public.schools_enroll_student(uuid,uuid,text,text,uuid) to authenticated;

create function schools_private.write_set_attendance(p_school_id uuid,p_student_id uuid,p_day date,p_status text) returns void language plpgsql security definer set search_path='' as $$
begin
 if not schools_private.has_role(p_school_id,array['owner','principal','vice_principal','administrator']::public.school_role[])
 and not (schools_private.has_role(p_school_id,array['teacher']::public.school_role[]) and exists(
 select 1 from public.school_students s join schools_private.teacher_classes c on c.school_id=s.school_id and c.class_id=s.class_id
 where s.school_id=p_school_id and s.id=p_student_id and c.teacher_user_id=auth.uid()))
 then raise exception 'Attendance change not authorized' using errcode='42501'; end if;
 insert into public.school_attendance values(p_school_id,p_student_id,p_day,p_status)
 on conflict(school_id,student_id,day) do update set status=excluded.status where public.school_attendance.status is distinct from excluded.status;
 if not found then raise exception 'Attendance unchanged'; end if;
 perform schools_private.log_write(p_school_id,'attendance.'||p_status,p_student_id); end;
$$;
revoke all on function schools_private.write_set_attendance(uuid,uuid,date,text) from public,anon,authenticated;
grant execute on function schools_private.write_set_attendance(uuid,uuid,date,text) to authenticated;
create function public.schools_set_attendance(p_school_id uuid,p_student_id uuid,p_day date,p_status text) returns void language sql security invoker set search_path='' as $$
 select schools_private.write_set_attendance(p_school_id,p_student_id,p_day,p_status);
$$;
revoke all on function public.schools_set_attendance(uuid,uuid,date,text) from public,anon,authenticated;
grant execute on function public.schools_set_attendance(uuid,uuid,date,text) to authenticated;

create function schools_private.platform_schools(p_limit integer, p_offset integer)
returns table(id uuid,name text,slug text,status text,created_at timestamptz)
language plpgsql stable security definer set search_path='' as $$
begin
 if not schools_private.operator() then raise exception 'Platform authorization required' using errcode='42501'; end if;
 return query select s.id,s.name,s.slug,s.status,s.created_at from public.schools s
 order by s.created_at desc,s.id limit least(100,greatest(1,coalesce(p_limit,30))) offset greatest(0,coalesce(p_offset,0));
end;
$$;
create function public.schools_platform_schools(p_limit integer default 30,p_offset integer default 0)
returns table(id uuid,name text,slug text,status text,created_at timestamptz)
language sql stable security invoker set search_path='' as $$
 select * from schools_private.platform_schools(p_limit,p_offset);
$$;
revoke all on function schools_private.platform_schools(integer,integer),public.schools_platform_schools(integer,integer) from public, anon,authenticated;
grant execute on function schools_private.platform_schools(integer,integer),public.schools_platform_schools(integer,integer) to authenticated;

create policy owner_memberships_read on public.school_memberships for select to authenticated
using (schools_private.has_role(school_id,array['owner']::public.school_role[]));
commit;
