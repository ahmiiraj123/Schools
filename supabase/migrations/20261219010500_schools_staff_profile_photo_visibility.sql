begin;
-- Previously uploaded self-only photos do not become visible.
alter table schools_private.profile_photos
 add column show_in_staff_directory boolean not null default false;

create function schools_private.staff_photo_account_eligible(p_school_id uuid,p_user_id uuid)
returns boolean language sql stable security definer set search_path='' as $$
 select exists(select 1 from auth.users u
   join public.school_memberships m on m.user_id=u.id
   join public.schools s on s.id=m.school_id
   where m.school_id=p_school_id and m.user_id=p_user_id and m.active
     and m.role in ('owner','principal','vice_principal','administrator','receptionist','accountant','hr_manager','teacher','librarian','transport_manager','driver','exam_officer','support_staff','nurse') and s.status='active'
     and u.email_confirmed_at is not null and u.deleted_at is null
     and (u.banned_until is null or u.banned_until<=statement_timestamp()))
 and not exists(select 1 from public.school_memberships m
   where m.school_id=p_school_id and m.user_id=p_user_id and m.active and m.role='student')
 and not exists(select 1 from public.school_students p
   where p.school_id=p_school_id and p.user_id=p_user_id)
$$;
revoke all on function schools_private.staff_photo_account_eligible(uuid,uuid) from public,anon,authenticated,service_role;

create function public.schools_my_staff_photo_visibility(p_school_id uuid,p_show boolean default null,p_adult_confirmed boolean default null)
returns jsonb language plpgsql security definer set search_path='' as $$
declare v_actor uuid:=auth.uid();v_eligible boolean;v_visible boolean;
begin
 if v_actor is null or not coalesce(schools_private.has_role(p_school_id,null),false) then
  raise exception 'Profile settings unavailable' using errcode='42501';
 end if;
 v_eligible:=schools_private.staff_photo_account_eligible(p_school_id,v_actor);
 if p_show then
  if not v_eligible or p_adult_confirmed is distinct from true then
   raise exception 'Staff photo sharing is for verified adult staff accounts only' using errcode='42501';
  end if;
  update schools_private.profile_photos p set show_in_staff_directory=true
   where p.school_id=p_school_id and p.user_id=v_actor;
  if not found then
   raise exception 'Save a profile photo before enabling directory sharing' using errcode='22023';
  end if;
 elsif p_show=false then
  update schools_private.profile_photos p set show_in_staff_directory=false
   where p.school_id=p_school_id and p.user_id=v_actor;
 end if;
 select p.show_in_staff_directory into v_visible from schools_private.profile_photos p
  where p.school_id=p_school_id and p.user_id=v_actor;
 return jsonb_build_object('eligible',v_eligible,'show_in_staff_directory',v_eligible and coalesce(v_visible,false));
end;
$$;
revoke all on function public.schools_my_staff_photo_visibility(uuid,boolean,boolean) from public,anon,authenticated,service_role;
grant execute on function public.schools_my_staff_photo_visibility(uuid,boolean,boolean) to authenticated;

create function public.schools_staff_directory_avatars(
 p_school_id uuid,p_surface text,p_limit integer default 24,p_offset integer default 0)
returns table(user_id uuid,jpeg_base64 text)
language plpgsql stable security definer set search_path='' as $$
begin
 if auth.uid() is null or not coalesce(case p_surface
  when 'teachers' then schools_private.has_role(p_school_id,array['owner','principal','vice_principal','administrator']::public.school_role[])
  when 'staff_access' then schools_private.has_role(p_school_id,array['owner']::public.school_role[])
  else false end,false) then
  raise exception 'Staff avatar directory unavailable' using errcode='42501';
 end if;
 if p_limit is null or p_limit not between 1 and 24 or p_offset is null or p_offset not between 0 and 10000 then
  raise exception 'Invalid staff avatar page' using errcode='22023';
 end if;
 return query
 select p.user_id,replace(encode(p.jpeg,'base64'),chr(10),'')
 from schools_private.profile_photos p
 where p.school_id=p_school_id and p.show_in_staff_directory
   and schools_private.staff_photo_account_eligible(p_school_id,p.user_id)
   and (p_surface='staff_access' or exists(select 1 from public.school_memberships m
     where m.school_id=p_school_id and m.user_id=p.user_id and m.active and m.role='teacher'))
 order by p.user_id limit p_limit offset p_offset;
end;
$$;
revoke all on function public.schools_staff_directory_avatars(uuid,text,integer,integer) from public,anon,authenticated,service_role;
grant execute on function public.schools_staff_directory_avatars(uuid,text,integer,integer) to authenticated;
commit;
