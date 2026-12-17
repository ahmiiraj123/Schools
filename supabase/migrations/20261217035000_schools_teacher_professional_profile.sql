begin;

-- Optional self-reported details, not official HR or verified qualifications.
alter table schools_private.teacher_self_profiles
 add column qualifications text check(char_length(qualifications) between 1 and 200),
 add column experience_years integer check(experience_years between 0 and 100),
 add column languages text check(char_length(languages) between 1 and 120);

create or replace function schools_private.my_teacher_profile(tenant uuid)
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
    'qualifications',p.qualifications,'experience_years',p.experience_years,'languages',p.languages,
    'login_email',account_email,'role','teacher','official_display_name',d.display_name,
    'subjects',(select coalesce(jsonb_agg(jsonb_build_object('subject_id',s.id,'subject_name',s.name,'class_name',c.name)
      order by lower(s.name),s.id,lower(c.name),c.id),'[]'::jsonb)
     from public.school_teacher_subjects x
     join public.school_classes c on c.school_id=x.school_id and c.id=x.class_id
     join public.school_subjects s on s.school_id=x.school_id and s.id=x.subject_id
     where x.school_id=tenant and x.teacher_user_id=actor))
 into result from (select actor as user_id) a
 left join schools_private.teacher_self_profiles p on (p.school_id,p.user_id)=(tenant,a.user_id)
 left join public.school_staff_directory d on (d.school_id,d.user_id)=(tenant,a.user_id);
 return result;
end $$;

create function schools_private.write_teacher_profile(tenant uuid, preferred text, phone text, about text, qualifications text, years integer, languages text, update_professional boolean)
returns jsonb language plpgsql security definer set search_path='' as $$
declare actor uuid:=auth.uid();
 n text:=nullif(btrim(preferred,E' \t\r\n'),'');
 p text:=nullif(btrim(phone,E' \t\r\n'),'');
 b text:=nullif(btrim(replace(about,E'\r\n',E'\n'),E' \t\r\n'),'');
 q text:=nullif(btrim(qualifications,E' \t\r\n'),'');
 l text:=nullif(btrim(languages,E' \t\r\n'),'');
begin
 perform schools_private.my_teacher_profile(tenant);
 perform 1 from public.school_memberships m where m.school_id=tenant and m.user_id=actor and m.role='teacher' and m.active for share;
 if not found then raise exception 'Your teacher profile is not available in this school' using errcode='42501';end if;
 if char_length(q)>200 or q~'[[:cntrl:]]' or char_length(l)>120 or l~'[[:cntrl:]]'
    or years not between 0 and 100 or char_length(n)>100 or n~'[[:cntrl:]]' or char_length(b)>500
    or regexp_replace(b,E'[\n\t]','','g')~'[[:cntrl:]]'
    or (p is not null and (char_length(p)>40 or p !~ '^\+?[0-9() .-]+$'
      or char_length(regexp_replace(p,'[^0-9]','','g')) not between 5 and 15)) then
  raise exception 'The profile fields are not valid' using errcode='22023';
 end if;
 insert into schools_private.teacher_self_profiles as current(school_id,user_id,preferred_name,contact_phone,bio,qualifications,experience_years,languages)
 values(tenant,actor,n,p,b,q,years,l)
 on conflict(school_id,user_id) do update set preferred_name=excluded.preferred_name,
  contact_phone=excluded.contact_phone,bio=excluded.bio,
  qualifications=case when update_professional then excluded.qualifications else current.qualifications end,
  experience_years=case when update_professional then excluded.experience_years else current.experience_years end,
  languages=case when update_professional then excluded.languages else current.languages end,
  updated_at=statement_timestamp();
 delete from schools_private.teacher_self_profiles x where x.school_id=tenant and x.user_id=actor
  and num_nonnulls(x.preferred_name,x.contact_phone,x.bio,x.qualifications,x.experience_years,x.languages)=0;
 return schools_private.my_teacher_profile(tenant);
end $$;


-- Older open tabs may still save the three original fields. Preserve new details.
create or replace function schools_private.save_my_teacher_profile(tenant uuid, preferred text, phone text, about text)
returns jsonb language sql security definer set search_path='' as $$
 select schools_private.write_teacher_profile(tenant,preferred,phone,about,null,null,null,false)
$$;

create function schools_private.save_teacher_professional(tenant uuid, preferred text, phone text, about text, qualifications text, years integer, languages text)
returns jsonb language sql security definer set search_path='' as $$
 select schools_private.write_teacher_profile(tenant,preferred,phone,about,qualifications,years,languages,true)
$$;

create function public.schools_save_my_teacher_profile_v2(p_school_id uuid,p_preferred_name text,p_contact_phone text,p_bio text,
 p_qualifications text,p_experience_years integer,p_languages text)
returns jsonb language sql security invoker set search_path='' as $$
 select schools_private.save_teacher_professional(p_school_id,p_preferred_name,p_contact_phone,p_bio,p_qualifications,p_experience_years,p_languages)
$$;

revoke all on function schools_private.write_teacher_profile(uuid,text,text,text,text,integer,text,boolean),
 schools_private.save_teacher_professional(uuid,text,text,text,text,integer,text),
 public.schools_save_my_teacher_profile_v2(uuid,text,text,text,text,integer,text)
 from public,anon,authenticated,service_role;
grant execute on function schools_private.save_teacher_professional(uuid,text,text,text,text,integer,text),
 public.schools_save_my_teacher_profile_v2(uuid,text,text,text,text,integer,text) to authenticated;
notify pgrst,'reload schema';
commit;
