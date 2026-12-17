begin;
create table schools_private.lesson_feedback (
 school_id uuid not null references public.schools(id) on delete cascade, lesson_id uuid not null, student_id uuid not null, teacher_id uuid not null,
 lesson_month date not null,
 teacher_satisfaction integer not null check (teacher_satisfaction between 1 and 5),
 teacher_clarity integer not null check (teacher_clarity between 1 and 5),
 school_environment integer not null check (school_environment between 1 and 5),
 school_resources integer not null check (school_resources between 1 and 5),
 primary key(school_id,lesson_id,student_id)
);
alter table schools_private.lesson_feedback enable row level security;
revoke all on schools_private.lesson_feedback from public,anon,authenticated,service_role;
create index lesson_feedback_school_month on schools_private.lesson_feedback(school_id,lesson_month,teacher_id);

-- Accept only the frozen, published roster, including any authoritative attendance correction.
-- A substitute updates school_lessons.teacher_user_id before marks exist.
create function schools_private.eligible_lesson_feedback(t uuid, target uuid)
returns table(lesson_id uuid,student_id uuid,teacher_id uuid,subject_name text,class_name text,teacher_name text,ends_at timestamptz)
language sql stable security definer set search_path='' as $$
 select l.id,s.id,l.teacher_user_id,sub.name::text,c.name::text,coalesce(d.display_name,'Teacher')::text,l.ends_at
 from public.school_students s
 join schools_private.lesson_attendance_publications p on p.school_id=s.school_id and s.id=any(p.pupil_ids)
 join public.school_lessons l on l.school_id=p.school_id and l.id=p.lesson_id
 join public.school_subjects sub on sub.school_id=l.school_id and sub.id=l.subject_id
 join public.school_classes c on c.school_id=l.school_id and c.id=l.class_id
 left join schools_private.lesson_attendance m on m.school_id=l.school_id and m.lesson_id=l.id and m.student_id=s.id
 left join public.school_staff_directory d on d.school_id=l.school_id and d.user_id=l.teacher_user_id
 where s.school_id=t and s.user_id=(select auth.uid()) and l.teacher_user_id is not null and l.teacher_user_id<>s.user_id
 and (target is null or l.id=target)
 and l.ends_at<=statement_timestamp() and l.ends_at>statement_timestamp()-interval '168 hours'
 and schools_private.visible_register_status(t,l.id,s.id,l.begins_at,m.status,m.teacher_draft,p.published_at)::text='present'
 and not exists(select from schools_private.lesson_feedback f where f.school_id=t and f.lesson_id=l.id and f.student_id=s.id)
 order by l.ends_at desc,l.id;
$$;
create function public.schools_my_lesson_feedback(p_school_id uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
 if auth.uid() is null or not coalesce(schools_private.has_role(p_school_id,array['student']::public.school_role[]),false) then
  raise exception 'Student feedback access required' using errcode='42501';end if;
 return (select coalesce(jsonb_agg(jsonb_build_object('lesson_id',l.lesson_id,'subject_name',l.subject_name,
  'class_name',l.class_name,'teacher_name',l.teacher_name,'ends_at',l.ends_at) order by l.ends_at desc,l.lesson_id),'[]'::jsonb)
  from schools_private.eligible_lesson_feedback(p_school_id,null) l);
end $$;
create function public.schools_submit_lesson_feedback(p_school_id uuid,p_lesson_id uuid,p_teacher_satisfaction integer,
 p_teacher_clarity integer,p_school_environment integer,p_school_resources integer)
returns jsonb language plpgsql security definer set search_path='' as $$
declare e record;
begin
 if auth.uid() is null or not coalesce(schools_private.has_role(p_school_id,array['student']::public.school_role[]),false) then
  raise exception 'Student feedback access required' using errcode='42501';end if;
 if p_lesson_id is null or exists(select from unnest(array[p_teacher_satisfaction,p_teacher_clarity,p_school_environment,p_school_resources]) x where x is null or x not between 1 and 5) then
  raise exception 'Select one to five stars for each question' using errcode='22023';end if;
 perform schools_private.lock_attendance_register(p_school_id,p_lesson_id);
 select * into e from schools_private.eligible_lesson_feedback(p_school_id,p_lesson_id);
 if not found then raise exception 'Lesson feedback is not available or has already been submitted' using errcode='42501';end if;
 insert into schools_private.lesson_feedback values(p_school_id,e.lesson_id,e.student_id,e.teacher_id,
 date_trunc('month',e.ends_at at time zone schools_private.planning_zone(p_school_id))::date,
 p_teacher_satisfaction,p_teacher_clarity,p_school_environment,p_school_resources);
 return jsonb_build_object('submitted',true);
end $$;

-- Publish only closed months with enough distinct students. No filters or raw counts.
create function schools_private.lesson_feedback_aggregate(t uuid,teacher uuid)
returns jsonb language sql stable security definer set search_path='' as $$
 select coalesce(jsonb_agg(report order by lesson_month),'[]'::jsonb)
 from (
  select lesson_month,case when teacher is null then jsonb_build_object('month',lesson_month,
   'school_environment',round(avg(school_environment),1),'school_resources',round(avg(school_resources),1))
  else jsonb_build_object('month',lesson_month,
   'teacher_satisfaction',round(avg(teacher_satisfaction),1),'teacher_clarity',round(avg(teacher_clarity),1)) end report
  from (
   select lesson_month,student_id,avg(teacher_satisfaction) teacher_satisfaction,avg(teacher_clarity) teacher_clarity,
    avg(school_environment) school_environment,avg(school_resources) school_resources
   from schools_private.lesson_feedback
   where school_id=t and (teacher is null or teacher_id=teacher)
   and lesson_month>=date_trunc('month',statement_timestamp() at time zone schools_private.planning_zone(t))::date-interval '6 months'
   and ((lesson_month+interval '1 month') at time zone schools_private.planning_zone(t)) + interval '168 hours' <= statement_timestamp()
   group by lesson_month,student_id
  ) student_averages
  group by lesson_month having count(*)>=5
 ) grouped;
$$;
create function public.schools_my_teacher_feedback_summary(p_school_id uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
 if auth.uid() is null or not coalesce(schools_private.has_role(p_school_id,array['teacher']::public.school_role[]),false) then
  raise exception 'Teacher feedback access required' using errcode='42501';end if;
 return schools_private.lesson_feedback_aggregate(p_school_id,auth.uid());
end $$;
create function public.schools_school_feedback_summary(p_school_id uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
 if auth.uid() is null or not coalesce(schools_private.has_role(p_school_id,array['owner','administrator']::public.school_role[]),false) then
  raise exception 'School feedback access required' using errcode='42501';end if;
 return schools_private.lesson_feedback_aggregate(p_school_id,null);
end $$;
revoke all on function schools_private.eligible_lesson_feedback(uuid,uuid),schools_private.lesson_feedback_aggregate(uuid,uuid),
 public.schools_my_lesson_feedback(uuid),public.schools_submit_lesson_feedback(uuid,uuid,integer,integer,integer,integer),
 public.schools_my_teacher_feedback_summary(uuid),public.schools_school_feedback_summary(uuid)
 from public,anon,authenticated,service_role;
grant execute on function public.schools_my_lesson_feedback(uuid),
 public.schools_submit_lesson_feedback(uuid,uuid,integer,integer,integer,integer),
 public.schools_my_teacher_feedback_summary(uuid),public.schools_school_feedback_summary(uuid) to authenticated;
notify pgrst,'reload schema';
commit;
