begin;

alter table public.school_classes add column room_number text
 check (room_number is null or (room_number=btrim(room_number) and char_length(room_number) between 1 and 80));

create function schools_private.current_class_year(p_school_id uuid)
returns text language plpgsql stable security definer set search_path='' as $$
declare local_day date; label text; first_year int;
begin
 perform schools_private.require_staff(p_school_id,false);
 select (now() at time zone coalesce((select s.timezone from public.school_settings s where s.school_id=p_school_id),'UTC'))::date into local_day;
 select y.name into label from public.school_academic_years y
 where y.school_id=p_school_id and local_day between y.starts_on and y.ends_on
 order by y.starts_on desc,y.id limit 1;
 if label is not null then return label; end if;
 first_year:=extract(year from local_day)::int-case when extract(month from local_day)<9 then 1 else 0 end;
 return first_year::text||'–'||right((first_year+1)::text,2);
end $$;
revoke all on function schools_private.current_class_year(uuid) from public,anon,authenticated;
grant execute on function schools_private.current_class_year(uuid) to authenticated;
create function public.schools_current_class_year(p_school_id uuid)
returns text language sql stable security invoker set search_path='' as $$
 select schools_private.current_class_year(p_school_id)
$$;
revoke all on function public.schools_current_class_year(uuid) from public,anon,authenticated;
grant execute on function public.schools_current_class_year(uuid) to authenticated;

create function schools_private.save_class_room(p_school_id uuid,p_branch_id uuid,p_name text,p_room_number text,p_class_id uuid)
returns uuid language plpgsql security definer set search_path='' as $$
declare saved uuid;
begin
 perform schools_private.require_staff(p_school_id,false);
 if p_name is null or char_length(btrim(p_name)) not between 1 and 100 or p_room_number is null or char_length(btrim(p_room_number)) not between 1 and 80
 or not exists(select 1 from public.school_branches b where b.school_id=p_school_id and b.id=p_branch_id) then
  raise exception 'Enter a class name and room number, and choose a school branch' using errcode='22023';
 end if;
 if p_class_id is null then
  insert into public.school_classes(school_id,branch_id,name,room_number,academic_year)
  values(p_school_id,p_branch_id,btrim(p_name),btrim(p_room_number),schools_private.current_class_year(p_school_id))
  returning id into saved;
 else
  update public.school_classes set branch_id=p_branch_id,name=btrim(p_name),room_number=btrim(p_room_number)
  where school_id=p_school_id and id=p_class_id returning id into saved;
  if saved is null then raise exception 'Class not found in this school' using errcode='22023'; end if;
 end if;
 perform schools_private.log_write(p_school_id,case when p_class_id is null then 'class.create' else 'class.update' end,saved);
 return saved;
end $$;
revoke all on function schools_private.save_class_room(uuid,uuid,text,text,uuid) from public,anon,authenticated;
grant execute on function schools_private.save_class_room(uuid,uuid,text,text,uuid) to authenticated;
create function public.schools_save_class_room(p_school_id uuid,p_branch_id uuid,p_name text,p_room_number text,p_class_id uuid default null)
returns uuid language sql security invoker set search_path='' as $$
 select schools_private.save_class_room(p_school_id,p_branch_id,p_name,p_room_number,p_class_id)
$$;
revoke all on function public.schools_save_class_room(uuid,uuid,text,text,uuid) from public,anon,authenticated;
grant execute on function public.schools_save_class_room(uuid,uuid,text,text,uuid) to authenticated;

create function schools_private.timetable_teachers(p_school_id uuid,p_class_id uuid)
returns table(user_id uuid,display_name text,email text,membership_active boolean,assigned boolean)
language plpgsql stable security definer set search_path='' as $$
begin
 if not schools_private.academic_lead(p_school_id) then
  raise exception 'School timetable access required' using errcode='42501';
 end if;
 if p_class_id is not null and not exists(select 1 from public.school_classes c where c.school_id=p_school_id and c.id=p_class_id) then
  raise exception 'Class not found in this school' using errcode='22023';
 end if;
 return query
 with teachers as (
  select m.user_id from public.school_memberships m where m.school_id=p_school_id and m.role='teacher' and m.active
  union
  select tc.teacher_user_id from schools_private.teacher_classes tc where tc.school_id=p_school_id and tc.class_id=p_class_id
 )
 select t.user_id,nullif(btrim(d.display_name),''),case when u.email_confirmed_at is not null then u.email::text end,
        coalesce(m.active,false),tc.teacher_user_id is not null
 from teachers t
 join auth.users u on u.id=t.user_id
 left join public.school_staff_directory d on d.school_id=p_school_id and d.user_id=t.user_id
 left join public.school_memberships m on m.school_id=p_school_id and m.user_id=t.user_id and m.role='teacher'
 left join schools_private.teacher_classes tc on tc.school_id=p_school_id and tc.teacher_user_id=t.user_id and tc.class_id=p_class_id
 order by lower(coalesce(nullif(btrim(d.display_name),''),case when u.email_confirmed_at is not null then u.email::text end,'')),t.user_id;
end $$;
revoke all on function schools_private.timetable_teachers(uuid,uuid) from public,anon,authenticated;
grant execute on function schools_private.timetable_teachers(uuid,uuid) to authenticated;
create function public.schools_timetable_teachers(p_school_id uuid,p_class_id uuid default null)
returns table(user_id uuid,display_name text,email text,membership_active boolean,assigned boolean)
language sql stable security invoker set search_path='' as $$
 select * from schools_private.timetable_teachers(p_school_id,p_class_id)
$$;
revoke all on function public.schools_timetable_teachers(uuid,uuid) from public,anon,authenticated;
grant execute on function public.schools_timetable_teachers(uuid,uuid) to authenticated;

create function schools_private.guard_lesson_teacher()
returns trigger language plpgsql security definer set search_path='' as $$
begin
 if tg_op='UPDATE' and new.school_id=old.school_id and new.teacher_user_id=old.teacher_user_id then return new; end if;
 perform 1 from public.school_memberships m where m.school_id=new.school_id and m.user_id=new.teacher_user_id and m.role='teacher' and m.active for share;
 if not found then raise exception 'Choose an active teacher from this school' using errcode='42501'; end if;
 return new;
end $$;
revoke all on function schools_private.guard_lesson_teacher() from public,anon,authenticated;
create trigger school_lessons_active_teacher before insert or update of school_id,teacher_user_id on public.school_lessons
 for each row execute function schools_private.guard_lesson_teacher();

commit;

