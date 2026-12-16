begin;

-- Optional self-entered preferences, deliberately separate from official staff
-- records and all identity, role, access, timetable and payroll tables.
create table schools_private.teacher_self_profiles (
 school_id uuid not null,
 user_id uuid not null,
 teacher_role public.school_role generated always as ('teacher'::public.school_role) stored,
 preferred_name text check(char_length(preferred_name) between 1 and 100),
 contact_phone text check(char_length(contact_phone) between 5 and 40),
 bio text check(char_length(bio) between 1 and 500),
 updated_at timestamptz not null default statement_timestamp(),
 primary key(school_id,user_id),
 foreign key(school_id,user_id,teacher_role)
 references public.school_memberships(school_id,user_id,role) on delete cascade
);
alter table schools_private.teacher_self_profiles enable row level security;
revoke all on schools_private.teacher_self_profiles from public,anon,authenticated,service_role;

create function schools_private.my_teacher_profile(tenant uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare actor uuid:=auth.uid(); account_email text; result jsonb;
begin
 if actor is null or not coalesce(schools_private.has_role(tenant,array['teacher']::public.school_role[]),false) then
  raise exception 'Your teacher profile is not available in this school' using errcode='42501';
 end if;
 select u.email into account_email from auth.users u where u.id=actor and u.deleted_at is null
  and (u.banned_until is null or u.banned_until<=statement_timestamp());
 if not found then raise exception 'Your teacher profile is not available in this school' using errcode='42501';end if;
 select jsonb_build_object('preferred_name',p.preferred_name,'contact_phone',p.contact_phone,'bio',p.bio,
    'login_email',account_email,'role','teacher','official_display_name',d.display_name)
 into result from (select actor as user_id) a
 left join schools_private.teacher_self_profiles p on (p.school_id,p.user_id)=(tenant,a.user_id)
 left join public.school_staff_directory d on (d.school_id,d.user_id)=(tenant,a.user_id);
 return result;
end $$;

create function schools_private.save_my_teacher_profile(tenant uuid, preferred text, phone text, about text)
returns jsonb language plpgsql security definer set search_path='' as $$
declare actor uuid:=auth.uid();
 n text:=nullif(btrim(preferred,E' \t\r\n'),'');
 p text:=nullif(btrim(phone,E' \t\r\n'),'');
 b text:=nullif(btrim(replace(about,E'\r\n',E'\n'),E' \t\r\n'),'');
begin
 perform schools_private.my_teacher_profile(tenant);
 perform 1 from public.school_memberships m where m.school_id=tenant and m.user_id=actor and m.role='teacher' and m.active for share;
 if not found then raise exception 'Your teacher profile is not available in this school' using errcode='42501';end if;
 if char_length(n)>100 or n~'[[:cntrl:]]' or char_length(b)>500
    or regexp_replace(b,E'[\n\t]','','g')~'[[:cntrl:]]'
    or (p is not null and (char_length(p)>40 or p !~ '^\+?[0-9() .-]+$'
      or char_length(regexp_replace(p,'[^0-9]','','g')) not between 5 and 15)) then
  raise exception 'The profile fields are not valid' using errcode='22023';
 end if;
 if n is null and p is null and b is null then
  delete from schools_private.teacher_self_profiles x where x.school_id=tenant and x.user_id=actor;
 else
  insert into schools_private.teacher_self_profiles(school_id,user_id,preferred_name,contact_phone,bio)
  values(tenant,actor,n,p,b)
  on conflict(school_id,user_id) do update set preferred_name=excluded.preferred_name,
    contact_phone=excluded.contact_phone,bio=excluded.bio,updated_at=statement_timestamp();
 end if;
 return schools_private.my_teacher_profile(tenant);
end $$;

create function public.schools_my_teacher_profile(p_school_id uuid)
returns jsonb language sql stable security invoker set search_path='' as $$
 select schools_private.my_teacher_profile(p_school_id)
$$;
create function public.schools_save_my_teacher_profile(p_school_id uuid,p_preferred_name text,p_contact_phone text,p_bio text)
returns jsonb language sql security invoker set search_path='' as $$
 select schools_private.save_my_teacher_profile(p_school_id,p_preferred_name,p_contact_phone,p_bio)
$$;
revoke all on function schools_private.my_teacher_profile(uuid),schools_private.save_my_teacher_profile(uuid,text,text,text),
 public.schools_my_teacher_profile(uuid),public.schools_save_my_teacher_profile(uuid,text,text,text)
 from public,anon,authenticated,service_role;
grant execute on function schools_private.my_teacher_profile(uuid),schools_private.save_my_teacher_profile(uuid,text,text,text),
 public.schools_my_teacher_profile(uuid),public.schools_save_my_teacher_profile(uuid,text,text,text) to authenticated;
commit;
