begin;

create function schools_private.platform_assign_first_owner(p_school_id uuid,p_owner_email text)
returns jsonb language plpgsql security definer set search_path='' as $$
declare
 normalized text := lower(btrim(p_owner_email));
 school_status text;
 candidates uuid[];
 chosen uuid;
begin
 if not schools_private.operator() then raise exception 'Platform MFA is required' using errcode='42501'; end if;
 if normalized is null or length(normalized)>254 or normalized !~ '^[^[:space:]@]+@[^[:space:]@]+[.][^[:space:]@]+$' then
  raise exception 'Enter the exact email of an existing confirmed account' using errcode='22023';
 end if;
 select s.status into school_status from public.schools s where s.id=p_school_id for update;
 if not found then raise exception 'School not found' using errcode='P0002'; end if;
 if school_status='suspended' then raise exception 'School is suspended' using errcode='42501'; end if;
 if exists (select 1 from public.school_memberships m where m.school_id=p_school_id and m.role='owner' and m.active) then
  raise exception 'This school already has an active owner' using errcode='23514';
 end if;
 select array_agg(u.id) into candidates from (
  select a.id from auth.users a where lower(a.email)=normalized
   and a.email_confirmed_at is not null and a.deleted_at is null
   and (a.banned_until is null or a.banned_until<=now()) limit 2 for share
 ) u;
 if coalesce(cardinality(candidates),0)<>1 then
  raise exception 'No unique confirmed and enabled account matches that email' using errcode='P0002';
 end if;
 chosen:=candidates[1];
 insert into public.school_memberships as m(school_id,user_id,role,active)
 values(p_school_id,chosen,'owner',true)
 on conflict(school_id,user_id,role) do update set active=true where not m.active;
 if not found then raise exception 'An active owner already exists' using errcode='23514'; end if;
 perform schools_private.log_write(p_school_id,'platform.owner.assign_first',chosen);
 return jsonb_build_object('school_id',p_school_id,'user_id',chosen,'role','owner','active',true);
end;
$$;

create function schools_private.platform_list_staff_memberships(p_school_id uuid,p_limit integer,p_offset integer)
returns table(user_id uuid,email text,role public.school_role,active boolean)
language plpgsql stable security definer set search_path='' as $$
begin
 if not schools_private.operator() then raise exception 'Platform MFA is required' using errcode='42501'; end if;
 if p_limit is null or p_limit not between 1 and 51 or p_offset is null or p_offset not between 0 and 100000 then
  raise exception 'Invalid staff page' using errcode='22023';
 end if;
 if not exists (select 1 from public.schools s where s.id=p_school_id) then raise exception 'School not found' using errcode='P0002'; end if;
 return query select m.user_id, a.email::text, m.role, m.active
 from public.school_memberships m join auth.users a on a.id=m.user_id
 where m.school_id=p_school_id and m.role not in ('student','parent')
 order by case when m.role='owner' and m.active then 0 when m.role='owner' then 1 else 2 end,m.user_id,m.role
 limit p_limit offset p_offset;
end;
$$;

create function schools_private.platform_set_staff_membership(p_school_id uuid,p_user_id uuid,p_role public.school_role,p_active boolean)
returns jsonb language plpgsql security definer set search_path='' as $$
declare school_status text; current_membership boolean;
begin
 if not schools_private.operator() then raise exception 'Platform MFA is required' using errcode='42501'; end if;
 if p_user_id is null or p_role is null or p_role in ('owner','student','parent') or p_active is null then
  raise exception 'Only existing non-owner staff roles can be changed here' using errcode='42501';
 end if;
 select s.status into school_status from public.schools s where s.id=p_school_id for update;
 if not found then raise exception 'School not found' using errcode='P0002'; end if;
 if school_status='suspended' then raise exception 'School is suspended' using errcode='42501'; end if;
 select m.active into current_membership from public.school_memberships m
 where m.school_id=p_school_id and m.user_id=p_user_id and m.role=p_role for update;
 if not found then raise exception 'Staff membership not found at this school' using errcode='P0002'; end if;
 if current_membership is distinct from p_active then
  if p_active and not exists (select 1 from auth.users a where a.id=p_user_id and a.email_confirmed_at is not null
   and a.deleted_at is null and (a.banned_until is null or a.banned_until<=now()) for share) then
   raise exception 'Staff account must be confirmed and enabled before activation' using errcode='42501';
  end if;
  update public.school_memberships m set active=p_active
  where m.school_id=p_school_id and m.user_id=p_user_id and m.role=p_role;
  perform schools_private.log_write(p_school_id,'platform.membership.'||p_role::text||case when p_active then '.activate' else '.deactivate' end,p_user_id);
 end if;
 return jsonb_build_object('school_id',p_school_id,'user_id',p_user_id,'role',p_role,'active',p_active);
end;
$$;

create function public.schools_platform_assign_first_owner(p_school_id uuid,p_owner_email text)
returns jsonb language sql security invoker set search_path='' as $$
 select schools_private.platform_assign_first_owner(p_school_id,p_owner_email);
$$;
create function public.schools_platform_list_staff_memberships(p_school_id uuid,p_limit integer default 25,p_offset integer default 0)
returns table(user_id uuid,email text,role public.school_role,active boolean)
language sql stable security invoker set search_path='' as $$
 select * from schools_private.platform_list_staff_memberships(p_school_id,p_limit,p_offset);
$$;
create function public.schools_platform_set_staff_membership(p_school_id uuid,p_user_id uuid,p_role public.school_role,p_active boolean)
returns jsonb language sql security invoker set search_path='' as $$
 select schools_private.platform_set_staff_membership(p_school_id,p_user_id,p_role,p_active);
$$;
revoke all on function schools_private.platform_assign_first_owner(uuid,text),schools_private.platform_list_staff_memberships(uuid,integer,integer),
 schools_private.platform_set_staff_membership(uuid,uuid,public.school_role,boolean),public.schools_platform_assign_first_owner(uuid,text),
 public.schools_platform_list_staff_memberships(uuid,integer,integer),public.schools_platform_set_staff_membership(uuid,uuid,public.school_role,boolean)
 from public,anon,authenticated;
grant execute on function schools_private.platform_assign_first_owner(uuid,text),schools_private.platform_list_staff_memberships(uuid,integer,integer),
 schools_private.platform_set_staff_membership(uuid,uuid,public.school_role,boolean),public.schools_platform_assign_first_owner(uuid,text),
 public.schools_platform_list_staff_memberships(uuid,integer,integer),public.schools_platform_set_staff_membership(uuid,uuid,public.school_role,boolean)
 to authenticated;

commit;
