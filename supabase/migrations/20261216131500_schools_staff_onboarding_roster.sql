create function schools_private.staff_onboarding_roster(t uuid, max_rows integer, page_offset integer)
returns table(user_id uuid, display_name text, role public.school_role)
language plpgsql stable security definer set search_path='' as $$
begin
  if not schools_private.has_role(t,array['owner','administrator','principal','hr_manager']::public.school_role[]) then
    raise exception 'School staff directory permission required' using errcode='42501';
  end if;
  if coalesce(page_offset,0) not between 0 and 100000 then raise exception 'Invalid staff directory page' using errcode='22023'; end if;
  return query
  select m.user_id, coalesce(nullif(btrim(d.display_name),''),nullif(u.email,''),'Staff member')::text, m.role
    from public.school_memberships m
    join auth.users u on u.id=m.user_id and u.email_confirmed_at is not null and u.deleted_at is null and (u.banned_until is null or u.banned_until<=now())
    left join public.school_staff_directory d on d.school_id=m.school_id and d.user_id=m.user_id
   where m.school_id=t and m.active and m.role not in ('parent','student')
   order by 2,m.user_id,m.role
   limit greatest(1,least(coalesce(max_rows,100),100)) offset coalesce(page_offset,0);
end $$;
create function public.schools_staff_onboarding_roster(p_school_id uuid,p_limit integer default 100,p_offset integer default 0)
returns table(user_id uuid, display_name text, role public.school_role)
language sql stable security invoker set search_path='' as $$
 select * from schools_private.staff_onboarding_roster(p_school_id,p_limit,p_offset)
$$;
revoke all on function schools_private.staff_onboarding_roster(uuid,integer,integer),public.schools_staff_onboarding_roster(uuid,integer,integer) from public,anon;
grant execute on function schools_private.staff_onboarding_roster(uuid,integer,integer),public.schools_staff_onboarding_roster(uuid,integer,integer) to authenticated;
