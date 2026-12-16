begin;
create function schools_private.my_in_class_results(p_school_id uuid,p_limit integer,p_offset integer)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare pupil uuid;
begin
 if not coalesce(schools_private.has_role(p_school_id,array['student']::public.school_role[]),false) then
  raise exception 'An active student account is required' using errcode='42501';
 end if;
 select s.id into pupil from public.school_students s where s.school_id=p_school_id and s.user_id=(select auth.uid());
 if pupil is null then return '[]'::jsonb;end if;
 return (select coalesce(jsonb_agg(to_jsonb(x) order by x.assessment_date desc,x.assessment_id),'[]'::jsonb) from (
  select a.id assessment_id,p.student_id,a.title,a.assessed_on assessment_date,'physical'::text source,
   p.marks,a.max_marks,a.passing_marks,c.name class_name,s.name subject_name,
   schools_private.physical_result_status(p.marks,p.missed,a.passing_marks) status
  from schools_private.physical_assessment_pupils p
  join schools_private.physical_assessments a on a.school_id=p.school_id and a.id=p.assessment_id
  join public.school_classes c on c.school_id=a.school_id and c.id=a.class_id
  join public.school_subjects s on s.school_id=a.school_id and s.id=a.subject_id
  where p.school_id=p_school_id and p.student_id=pupil and a.published
  order by a.assessed_on desc,a.id
  limit greatest(1,least(coalesce(p_limit,11),100)) offset greatest(0,coalesce(p_offset,0))
 ) x);
end $$;
create function public.schools_my_in_class_results(p_school_id uuid,p_limit integer default 11,p_offset integer default 0)
returns jsonb language sql stable security invoker set search_path='' as $$
 select schools_private.my_in_class_results(p_school_id,p_limit,p_offset)
$$;
revoke all on function schools_private.my_in_class_results(uuid,integer,integer),
 public.schools_my_in_class_results(uuid,integer,integer) from public,anon,authenticated;
grant execute on function schools_private.my_in_class_results(uuid,integer,integer),
 public.schools_my_in_class_results(uuid,integer,integer) to authenticated;
notify pgrst,'reload schema';
commit;
