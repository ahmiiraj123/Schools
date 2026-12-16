begin;

-- Manager-only demographic data; never add it to school_students' broad roster
-- projections, student self-service profile payload or profile-change requests.
create table schools_private.student_gender_details (
 school_id uuid not null,
 student_id uuid not null,
 gender text not null check (gender in ('female','male','non_binary','another','prefer_not_to_say')),
 primary key(school_id,student_id),
 foreign key(school_id,student_id) references public.school_students(school_id,id) on delete cascade
);
alter table schools_private.student_gender_details enable row level security;
revoke all on schools_private.student_gender_details from public,anon,authenticated;

create function schools_private.student_gender(p_school_id uuid,p_student_id uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare result jsonb;
begin
 if not coalesce(schools_private.student_profile_staff(p_school_id),false) then
  raise exception 'School administrator authorization required' using errcode='42501';
 end if;
 select jsonb_build_object('gender',g.gender) into result
 from public.school_students s left join schools_private.student_gender_details g
  on g.school_id=s.school_id and g.student_id=s.id
 where s.school_id=p_school_id and s.id=p_student_id;
 if not found then raise exception 'Student profile not available' using errcode='42501';end if;
 return result;
end $$;

create function schools_private.set_student_gender(p_school_id uuid,p_student_id uuid,p_gender text)
returns jsonb language plpgsql security definer set search_path='' as $$
begin
 if not coalesce(schools_private.student_profile_staff(p_school_id),false) then
  raise exception 'School administrator authorization required' using errcode='42501';
 end if;
 if p_gender is not null and p_gender not in ('female','male','non_binary','another','prefer_not_to_say') then
  raise exception 'Choose a supported gender option or leave it unset' using errcode='22023';
 end if;
 perform 1 from public.school_students where school_id=p_school_id and id=p_student_id for update;
 if not found then raise exception 'Student profile not available' using errcode='42501';end if;
 if p_gender is null then
  delete from schools_private.student_gender_details where school_id=p_school_id and student_id=p_student_id;
 else
  insert into schools_private.student_gender_details as g(school_id,student_id,gender)
  values(p_school_id,p_student_id,p_gender)
  on conflict(school_id,student_id) do update set gender=excluded.gender
   where g.gender is distinct from excluded.gender;
 end if;
 if found then
  perform schools_private.log_write(p_school_id,'student.gender.updated',p_student_id);
 end if;
 return jsonb_build_object('gender',p_gender);
end $$;

create function public.schools_student_gender(p_school_id uuid,p_student_id uuid)
returns jsonb language sql stable security invoker set search_path='' as $$
 select schools_private.student_gender(p_school_id,p_student_id)
$$;
create function public.schools_set_student_gender(p_school_id uuid,p_student_id uuid,p_gender text)
returns jsonb language sql security invoker set search_path='' as $$
 select schools_private.set_student_gender(p_school_id,p_student_id,p_gender)
$$;
revoke all on function schools_private.student_gender(uuid,uuid),schools_private.set_student_gender(uuid,uuid,text),
 public.schools_student_gender(uuid,uuid),public.schools_set_student_gender(uuid,uuid,text) from public,anon,authenticated;
grant execute on function schools_private.student_gender(uuid,uuid),schools_private.set_student_gender(uuid,uuid,text),
 public.schools_student_gender(uuid,uuid),public.schools_set_student_gender(uuid,uuid,text) to authenticated;

commit;
