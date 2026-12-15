create function schools_private.family_teacher_options(t uuid,s uuid)
returns table(user_id uuid,display_name text)
language plpgsql stable security definer set search_path='' as $$
begin
  if auth.uid() is null or not schools_private.family_guardian(t,s,(select auth.uid())) then
    raise exception 'Verified guardian required' using errcode='42501';
  end if;
  return query
    select tc.teacher_user_id,coalesce(d.display_name,'Assigned teacher')
    from public.school_students st
    join schools_private.teacher_classes tc on tc.school_id=st.school_id and tc.class_id=st.class_id
    join public.school_memberships tm on tm.school_id=tc.school_id and tm.user_id=tc.teacher_user_id and tm.role='teacher' and tm.active
    left join public.school_staff_directory d on d.school_id=tc.school_id and d.user_id=tc.teacher_user_id
    where st.school_id=t and st.id=s
    order by coalesce(d.display_name,'Assigned teacher'),tc.teacher_user_id limit 100;
end $$;
revoke all on function schools_private.family_teacher_options(uuid,uuid) from public,anon,authenticated;
grant execute on function schools_private.family_teacher_options(uuid,uuid) to authenticated;
create function public.schools_family_teacher_options(p_school_id uuid,p_student_id uuid)
returns table(user_id uuid,display_name text)
language sql stable security invoker set search_path='' as $$
select * from schools_private.family_teacher_options(p_school_id,p_student_id)
$$;
revoke all on function public.schools_family_teacher_options(uuid,uuid) from public,anon,authenticated;
grant execute on function public.schools_family_teacher_options(uuid,uuid) to authenticated;
