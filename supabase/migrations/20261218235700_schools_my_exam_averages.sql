begin;
-- Read only the signed-in pupil's published results and return one average per exam.
create function public.schools_my_exam_averages(p_school_id uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare actor uuid:=auth.uid(); zone text;
begin
 if actor is null or not coalesce(schools_private.has_role(p_school_id,array['student']::public.school_role[]),false) then
  raise exception 'Student exam summary access required.' using errcode='42501';
 end if;
 zone:=schools_private.planning_zone(p_school_id);
 return (with papers as (
  select e.class_id,e.group_id,case when e.group_id is null then e.id end solo_id,
   coalesce(g.name,e.name) name,r.score_percent,coalesce(e.results_published_at,e.scheduled_at) release_at
  from public.school_students st
  join public.school_exam_results r on r.school_id=st.school_id and r.student_id=st.id
  join public.school_exams e on e.school_id=r.school_id and e.id=r.exam_id
  left join public.school_exam_groups g on g.school_id=e.school_id and g.id=e.group_id
  where st.school_id=p_school_id and st.user_id=actor and e.published
   and r.score_percent between 0 and 100
 ), grouped as (
  select name,round(avg(score_percent),1) average_percent,count(*) published_subjects,max(release_at) release_at
  from papers group by class_id,group_id,solo_id,name order by max(release_at) desc nulls last,name limit 6
 ) select coalesce(jsonb_agg(jsonb_build_object('name',name,'average_percent',average_percent,
  'published_subjects',published_subjects,'release_day',(release_at at time zone zone)::date)
  order by release_at desc nulls last,name),'[]'::jsonb) from grouped);
end $$;
revoke all on function public.schools_my_exam_averages(uuid) from public,anon,authenticated,service_role;
grant execute on function public.schools_my_exam_averages(uuid) to authenticated;
notify pgrst,'reload schema';
commit;
