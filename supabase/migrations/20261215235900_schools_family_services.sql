begin;
create table public.school_family_appointments(
 school_id uuid not null,id uuid not null default gen_random_uuid(),student_id uuid not null,
 teacher_user_id uuid not null references auth.users(id),guardian_user_id uuid not null references auth.users(id),
 starts_at timestamptz not null,status text not null default 'requested' check(status in ('requested','confirmed','declined','cancelled')),
 created_at timestamptz not null default now(),
 check(isfinite(starts_at) and mod(extract(epoch from starts_at),1800)=0),
 primary key(school_id,id),foreign key(school_id,student_id) references public.school_students(school_id,id));
create unique index family_meeting_teacher_slot on public.school_family_appointments(teacher_user_id,starts_at) where status='confirmed';
create unique index family_meeting_guardian_slot on public.school_family_appointments(guardian_user_id,starts_at) where status='confirmed';
create unique index family_meeting_student_slot on public.school_family_appointments(school_id,student_id,starts_at) where status='confirmed';
create unique index family_meeting_duplicate_pending on public.school_family_appointments(school_id,student_id,teacher_user_id,guardian_user_id,starts_at)
where status in ('requested','confirmed');
create index family_meeting_school_time on public.school_family_appointments(school_id,starts_at);
create table public.school_support_tickets(
 school_id uuid not null references public.schools(id),id uuid not null default gen_random_uuid(),
 requester_user_id uuid not null references auth.users(id),subject text not null check(length(btrim(subject)) between 1 and 160),
 category text not null check(category in ('support','feedback')),status text not null default 'open' check(status in ('open','resolved')),
 created_at timestamptz not null default now(),resolved_at timestamptz,primary key(school_id,id));
create index family_ticket_requester on public.school_support_tickets(school_id,requester_user_id,created_at desc);
create function schools_private.family_staff(p_school uuid) returns boolean language sql stable security invoker set search_path='' as $$
select schools_private.has_role(p_school,array['owner','administrator','principal']::public.school_role[]) $$;
create function schools_private.family_guardian(p_school uuid,p_student uuid,p_user uuid) returns boolean
language sql stable security definer set search_path='' as $$
select (select auth.uid())=p_user and schools_private.has_role(p_school,array['parent']::public.school_role[])
 and exists(select 1 from schools_private.guardians g where g.school_id=p_school and g.student_id=p_student and g.guardian_user_id=p_user)
$$;
create function schools_private.family_teacher(p_school uuid,p_student uuid,p_user uuid) returns boolean
language sql stable security definer set search_path='' as $$
select (select auth.uid())=p_user and schools_private.has_role(p_school,array['teacher']::public.school_role[])
 and exists(select 1 from public.school_students s join schools_private.teacher_classes tc on tc.school_id=s.school_id and tc.class_id=s.class_id
 where s.school_id=p_school and s.id=p_student and tc.teacher_user_id=p_user)
$$;
revoke execute on function schools_private.family_staff(uuid),schools_private.family_guardian(uuid,uuid,uuid),schools_private.family_teacher(uuid,uuid,uuid) from public,anon,authenticated;
grant execute on function schools_private.family_staff(uuid),schools_private.family_guardian(uuid,uuid,uuid),schools_private.family_teacher(uuid,uuid,uuid) to authenticated;
alter table public.school_family_appointments enable row level security;
alter table public.school_support_tickets enable row level security;
revoke all on public.school_family_appointments,public.school_support_tickets from public,anon,authenticated;
grant select on public.school_family_appointments,public.school_support_tickets to authenticated;
create policy family_meetings_read on public.school_family_appointments for select to authenticated using (
 schools_private.family_staff(school_id) or schools_private.family_guardian(school_id,student_id,guardian_user_id) or schools_private.family_teacher(school_id,student_id,teacher_user_id));
create policy family_support_read on public.school_support_tickets for select to authenticated using (
 schools_private.family_staff(school_id) or (requester_user_id=(select auth.uid()) and schools_private.has_role(school_id)));
create function public.schools_family_request_meeting(p_school_id uuid,p_student_id uuid,p_teacher_user_id uuid,p_starts_at timestamptz) returns uuid language plpgsql security definer set search_path='' as $$
declare result uuid; meeting public.school_family_appointments%rowtype;
begin
 if (select auth.uid()) is null then raise exception 'Sign in required' using errcode='42501'; end if;
 if schools_private.family_guardian(p_school_id,p_student_id,(select auth.uid())) is not true then raise exception 'Verified guardian required' using errcode='42501'; end if;
 if p_starts_at is null or not isfinite(p_starts_at) or p_starts_at <= now() or p_starts_at > now()+interval '90 days' then raise exception 'Choose a slot within 90 days' using errcode='22023'; end if;
 if not exists(select 1 from public.school_students s
 join schools_private.teacher_classes tc on tc.school_id=s.school_id and tc.class_id=s.class_id
 join public.school_memberships tm on tm.school_id=tc.school_id and tm.user_id=tc.teacher_user_id and tm.role='teacher' and tm.active
 where s.school_id=p_school_id and s.id=p_student_id and tc.teacher_user_id=p_teacher_user_id) then raise exception 'Teacher unavailable' using errcode='22023'; end if;
 insert into public.school_family_appointments(school_id,student_id,teacher_user_id,guardian_user_id,starts_at) values (p_school_id,p_student_id,p_teacher_user_id,(select auth.uid()),p_starts_at) returning id into result;
 return result;
end;
$$;
revoke execute on function public.schools_family_request_meeting(uuid,uuid,uuid,timestamptz) from public,anon,authenticated;
grant execute on function public.schools_family_request_meeting(uuid,uuid,uuid,timestamptz) to authenticated;
create function public.schools_family_respond_meeting(p_school_id uuid,p_appointment_id uuid,p_accept boolean) returns uuid language plpgsql security definer set search_path='' as $$
declare result uuid; meeting public.school_family_appointments%rowtype;
begin
 if (select auth.uid()) is null then raise exception 'Sign in required' using errcode='42501'; end if;
 select * into meeting from public.school_family_appointments where school_id=p_school_id and id=p_appointment_id for update;
 if not found or not (schools_private.family_staff(p_school_id) or schools_private.family_teacher(p_school_id,meeting.student_id,meeting.teacher_user_id)) then raise exception 'Meeting unavailable' using errcode='42501'; end if;
 if p_accept is null or meeting.status<>'requested' or meeting.starts_at<=now() then raise exception 'Meeting is no longer awaiting a decision' using errcode='22023'; end if;
 if p_accept and (not exists(select 1 from public.school_students s
 join schools_private.teacher_classes tc on tc.school_id=s.school_id and tc.class_id=s.class_id
 join public.school_memberships tm on tm.school_id=tc.school_id and tm.user_id=tc.teacher_user_id and tm.role='teacher' and tm.active
 where s.school_id=p_school_id and s.id=meeting.student_id and tc.teacher_user_id=meeting.teacher_user_id) or not exists(
 select 1 from schools_private.guardians g join public.school_memberships gm on gm.school_id=g.school_id and gm.user_id=g.guardian_user_id and gm.role='parent' and gm.active
 where g.school_id=p_school_id and g.student_id=meeting.student_id and g.guardian_user_id=meeting.guardian_user_id)) then raise exception 'Teacher or guardian access changed' using errcode='22023'; end if;
 update public.school_family_appointments set status=case when p_accept then 'confirmed' else 'declined' end where school_id=p_school_id and id=p_appointment_id returning id into result;
 return result;
end;
$$;
revoke execute on function public.schools_family_respond_meeting(uuid,uuid,boolean) from public,anon,authenticated;
grant execute on function public.schools_family_respond_meeting(uuid,uuid,boolean) to authenticated;
create function public.schools_family_cancel_meeting(p_school_id uuid,p_appointment_id uuid) returns uuid language plpgsql security definer set search_path='' as $$
declare result uuid; meeting public.school_family_appointments%rowtype;
begin
 if (select auth.uid()) is null then raise exception 'Sign in required' using errcode='42501'; end if;
 select * into meeting from public.school_family_appointments where school_id=p_school_id and id=p_appointment_id for update;
 if not found or not (schools_private.family_staff(p_school_id) or schools_private.family_teacher(p_school_id,meeting.student_id,meeting.teacher_user_id) or schools_private.family_guardian(p_school_id,meeting.student_id,meeting.guardian_user_id)) then raise exception 'Meeting unavailable' using errcode='42501'; end if;
 if meeting.status not in ('requested','confirmed') or meeting.starts_at<=now() then raise exception 'Meeting cannot be cancelled' using errcode='22023'; end if;
 update public.school_family_appointments set status='cancelled' where school_id=p_school_id and id=p_appointment_id returning id into result;
 return result;
end;
$$;
revoke execute on function public.schools_family_cancel_meeting(uuid,uuid) from public,anon,authenticated;
grant execute on function public.schools_family_cancel_meeting(uuid,uuid) to authenticated;
create function public.schools_family_open_ticket(p_school_id uuid,p_subject text,p_category text) returns uuid language plpgsql security definer set search_path='' as $$
declare result uuid; meeting public.school_family_appointments%rowtype;
begin
 if (select auth.uid()) is null then raise exception 'Sign in required' using errcode='42501'; end if;
 if not schools_private.has_role(p_school_id) then raise exception 'Membership required' using errcode='42501'; end if;
 insert into public.school_support_tickets(school_id,requester_user_id,subject,category) values(p_school_id,(select auth.uid()),btrim(p_subject),p_category) returning id into result;
 return result;
end;
$$;
revoke execute on function public.schools_family_open_ticket(uuid,text,text) from public,anon,authenticated;
grant execute on function public.schools_family_open_ticket(uuid,text,text) to authenticated;
create function public.schools_family_resolve_ticket(p_school_id uuid,p_ticket_id uuid) returns uuid language plpgsql security definer set search_path='' as $$
declare result uuid; meeting public.school_family_appointments%rowtype;
begin
 if (select auth.uid()) is null then raise exception 'Sign in required' using errcode='42501'; end if;
 if not schools_private.family_staff(p_school_id) then raise exception 'Support access denied' using errcode='42501'; end if;
 update public.school_support_tickets set status='resolved',resolved_at=now() where school_id=p_school_id and id=p_ticket_id and status='open' returning id into result;
 if not found then raise exception 'Open ticket unavailable' using errcode='22023'; end if;
 return result;
end;
$$;
revoke execute on function public.schools_family_resolve_ticket(uuid,uuid) from public,anon,authenticated;
grant execute on function public.schools_family_resolve_ticket(uuid,uuid) to authenticated;
commit;
