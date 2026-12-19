begin;

-- Child-selective family read. Existing family-wide feeds cannot safely represent
-- one child's phase or grades when a guardian has multiple linked students.
create function public.schools_guardian_exam_feed(
 p_school_id uuid,p_student_id uuid,p_view text,p_limit integer default 26,p_offset integer default 0
) returns jsonb language plpgsql stable security definer set search_path='' as $$
declare linked_class uuid; zone text; today date;
begin
 select c.class_id into linked_class
 from schools_private.guardian_attendance_children(p_school_id) c where c.child_id=p_student_id;
 if not found then raise exception 'Linked child exams are unavailable' using errcode='42501'; end if;
 if p_view is null or p_view not in ('ongoing','upcoming','past','results') or p_limit is null or p_limit not between 1 and 51
  or p_offset is null or p_offset not between 0 and 10000 then
  raise exception 'Invalid exam view' using errcode='22023';
 end if;
 zone:=schools_private.planning_zone(p_school_id);
 today:=(statement_timestamp() at time zone zone)::date;
 return (
  with visible as (
   select coalesce(e.group_id,e.id) id,e.id paper_id,coalesce(g.name,e.name) name,
    coalesce(c.name,'Previous class') class_name,coalesce(s.name,'Subject') subject,e.scheduled_at,
    e.published,(e.schedule_published_at is not null or (e.group_id is null and e.published)) as date_released,e.class_id=linked_class and
     (e.schedule_published_at is not null or (e.group_id is null and e.published)) as date_visible,
    coalesce(e.results_published_at,e.scheduled_at) released_at,
    r.score_percent,
    case when r.score_percent is null or g.passing_percentage is null then null
     when r.score_percent>=g.passing_percentage then 'Pass' else 'Fail' end remark
   from public.school_exams e
   left join public.school_exam_groups g on g.school_id=e.school_id and g.class_id=e.class_id and g.id=e.group_id
   left join public.school_classes c on c.school_id=e.school_id and c.id=e.class_id
   left join public.school_subjects s on s.school_id=e.school_id and s.id=e.subject_id
   left join public.school_exam_results r on r.school_id=e.school_id and r.class_id=e.class_id
    and r.exam_id=e.id and r.student_id=p_student_id and e.published
   where e.school_id=p_school_id and (
    (e.class_id=linked_class and (e.schedule_published_at is not null or (e.group_id is null and e.published)))
    or (r.student_id is not null and (e.class_id=linked_class or exists(
     select from schools_private.student_class_history h where h.school_id=e.school_id and h.class_id=e.class_id and h.student_id=p_student_id)))
   )
  ), groups as (
   select id,name,class_name,
    case when count(*) filter(where date_visible)=0 or coalesce(bool_and(published) filter(where date_visible),true) or
     (max(scheduled_at) filter(where date_visible) at time zone zone)::date<today then 'past'
     when (min(scheduled_at) filter(where date_visible) at time zone zone)::date>today then 'upcoming'
     else 'ongoing' end as phase,
    min(scheduled_at) filter(where date_visible) first_date,
    max(scheduled_at) filter(where date_visible) last_date,
    coalesce(bool_and(published) filter(where date_visible),true) all_released,
    max(released_at) filter(where date_visible and published) schedule_released_at,
    max(released_at) filter(where score_percent is not null) own_released_at,
    jsonb_agg(jsonb_build_object('subject',subject,'scheduled_at',case when date_released then scheduled_at end,'published',published)
      order by scheduled_at,subject,paper_id) filter(where date_visible or score_percent is not null) schedule,
    jsonb_agg(jsonb_build_object('subject',subject,'score',score_percent,'remark',remark)
      order by scheduled_at,subject,paper_id) filter(where score_percent is not null) marks
   from visible group by id,name,class_name
  ), feed as (
   select id,name,class_name,phase,case when p_view='results' then own_released_at
    when phase='past' then case when all_released then coalesce(schedule_released_at,own_released_at,last_date) else last_date end
    else first_date end sort_at,
    case when p_view='results' then marks else schedule end papers
   from groups where (p_view='results' and own_released_at is not null) or p_view=phase
  ), page as (
   select * from feed order by case when p_view in ('upcoming','ongoing') then sort_at end asc,
    case when p_view in ('past','results') then sort_at end desc,id limit p_limit offset p_offset
  )
  select coalesce(jsonb_agg(jsonb_build_object('id',id,'name',name,'class_name',class_name,'time_zone',zone,
   'phase',phase,'sort_at',sort_at,'papers',papers) order by
    case when p_view in ('upcoming','ongoing') then sort_at end asc,case when p_view in ('past','results') then sort_at end desc,id),'[]'::jsonb)
  from page
 );
end $$;
revoke all on function public.schools_guardian_exam_feed(uuid,uuid,text,integer,integer)
 from public,anon,authenticated,service_role;
grant execute on function public.schools_guardian_exam_feed(uuid,uuid,text,integer,integer) to authenticated;
notify pgrst,'reload schema';
commit;
