begin;

create function schools_private.staff_leave_panel_allowed(tenant uuid)
returns boolean language sql stable security definer set search_path='' as $$
 select not (
  coalesce(schools_private.has_role(tenant,array['teacher']::public.school_role[]),false)
  and not coalesce(schools_private.has_role(tenant,array['owner','principal','vice_principal','administrator']::public.school_role[]),false)
  and exists(select from schools_private.teacher_panel_preferences p
   where p.school_id=tenant and p.teacher_user_id=(select auth.uid()) and not ('staff_leave'=any(p.panels)))
 )
$$;
revoke all on function schools_private.staff_leave_panel_allowed(uuid) from public,anon,authenticated,service_role;
grant execute on function schools_private.staff_leave_panel_allowed(uuid) to authenticated;

create policy staff_leave_panel_required on public.school_leave_requests
 as restrictive for insert to authenticated with check (schools_private.staff_leave_panel_allowed(school_id));

create function schools_private.request_staff_leave(tenant uuid, from_day date, through_day date, kind text)
returns uuid language plpgsql security definer set search_path='' as $$
declare actor uuid:=auth.uid(); staff public.school_role; old_staff public.school_role; request_id uuid; today date;
 supported_roles constant public.school_role[]:=array['owner','principal','vice_principal','administrator','receptionist',
  'accountant','hr_manager','teacher','librarian','transport_manager','driver','exam_officer','support_staff','nurse']::public.school_role[];
begin
 if actor is null or not coalesce(schools_private.has_role(tenant,supported_roles),false)
  or not schools_private.staff_leave_panel_allowed(tenant)
  or not exists(select from auth.users u where u.id=actor and u.email_confirmed_at is not null and u.deleted_at is null
    and (u.banned_until is null or u.banned_until<=statement_timestamp())) then
  raise exception 'Staff leave is not available for this account' using errcode='42501';
 end if;
 today:=(clock_timestamp() at time zone schools_private.planning_zone(tenant))::date;
 if from_day is null or through_day is null or not isfinite(from_day) or not isfinite(through_day)
  or from_day<today or through_day<from_day or through_day-from_day>365
  or kind is null or kind not in ('annual','personal','other') then
  raise exception 'Choose a valid current or future leave date range and category' using errcode='22023';
 end if;
 -- Serialize staff self-provisioning, exact retries and overlap checks per staff member.
 perform pg_advisory_xact_lock(hashtextextended(tenant::text||':'||actor::text,7125));
 select d.staff_role into old_staff from public.school_staff_directory d where d.school_id=tenant and d.user_id=actor for share;
 select m.role into staff from public.school_memberships m where m.school_id=tenant and m.user_id=actor
   and m.active and m.role=any(supported_roles) and (old_staff is null or m.role=old_staff)
   order by case m.role when 'teacher' then 0 else 1 end,m.role limit 1 for share;
 if staff is null then raise exception 'An active staff record is needed for leave' using errcode='42501';end if;
 if old_staff is null then
  insert into public.school_staff_directory(school_id,user_id,staff_role,display_name)
  values(tenant,actor,staff,initcap(replace(staff::text,'_',' '))) on conflict(school_id,user_id) do nothing;
 end if;
 -- The directory may have been entered by HR concurrently; never overwrite it.
 if not exists(select from public.school_staff_directory d join public.school_memberships m
   on (d.school_id,d.user_id,d.staff_role)=(m.school_id,m.user_id,m.role)
   where d.school_id=tenant and d.user_id=actor and m.active) then
  raise exception 'An active staff record is needed for leave' using errcode='42501';
 end if;
 select r.id into request_id from public.school_leave_requests r
 left join public.school_leave_decisions d on (d.school_id,d.request_id)=(r.school_id,r.id)
 where r.school_id=tenant and r.employee_id=actor and r.starts_on=from_day and r.ends_on=through_day and r.category=kind
 and d.decision is distinct from 'rejected' order by r.id limit 1;
 if request_id is not null then return request_id;end if;
 if exists(select from public.school_leave_requests r
  left join public.school_leave_decisions d on (d.school_id,d.request_id)=(r.school_id,r.id)
  where r.school_id=tenant and r.employee_id=actor and r.starts_on<=through_day and from_day<=r.ends_on
    and d.decision is distinct from 'rejected') then raise exception 'These dates overlap existing staff leave' using errcode='23505';end if;
 insert into public.school_leave_requests(school_id,employee_id,starts_on,ends_on,category)
 values(tenant,actor,from_day,through_day,kind) returning id into request_id;
 return request_id;
end $$;
create function public.schools_request_staff_leave(p_school_id uuid,p_starts_on date,p_ends_on date,p_category text)
returns uuid language sql security invoker set search_path='' as $$
 select schools_private.request_staff_leave(p_school_id,p_starts_on,p_ends_on,p_category)
$$;
revoke all on function schools_private.request_staff_leave(uuid,date,date,text),public.schools_request_staff_leave(uuid,date,date,text)
 from public,anon,authenticated,service_role;
grant execute on function schools_private.request_staff_leave(uuid,date,date,text),public.schools_request_staff_leave(uuid,date,date,text) to authenticated;
commit;
