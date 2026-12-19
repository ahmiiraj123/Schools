begin;

create function public.schools_my_teacher_appointments(p_school_id uuid,p_view text default 'upcoming',p_offset integer default 0)
returns jsonb language plpgsql stable security invoker set search_path='' as $$
declare
 actor uuid:=(select auth.uid());
 as_of timestamptz:=statement_timestamp();
 items jsonb;
 has_more boolean;
begin
 if actor is null or not coalesce(schools_private.has_role(p_school_id,array['teacher']::public.school_role[]),false) then
  raise exception 'Teacher access required' using errcode='42501';
 end if;
 if p_view is null or p_view not in ('upcoming','past') or p_offset is null or p_offset<0 or p_offset>10000 then
  raise exception 'Invalid appointment view' using errcode='22023';
 end if;
 with eligible as (
  select a.id,a.starts_at,a.status,s.display_name as student_name,
   case when p_view='upcoming' then a.starts_at end as upcoming_order,
   case when p_view='past' then a.starts_at end as history_order
  from public.school_family_appointments a
  join public.school_students s on s.school_id=a.school_id and s.id=a.student_id
  where a.school_id=p_school_id and a.teacher_user_id=actor
   and schools_private.family_teacher(a.school_id,a.student_id,a.teacher_user_id)
   and case when p_view='upcoming' then
    ((a.status='confirmed' and a.starts_at+interval '30 minutes'>as_of) or (a.status='requested' and a.starts_at>=as_of))
   else
    ((a.status='confirmed' and a.starts_at+interval '30 minutes'<=as_of)
     or (a.status='requested' and a.starts_at<as_of) or a.status in ('declined','cancelled'))
   end
 ), page as (
  select *, row_number() over(order by upcoming_order asc,history_order desc,id) pos from eligible
  order by upcoming_order asc,history_order desc,id offset p_offset limit 26
 )
 select coalesce(jsonb_agg(jsonb_build_object('starts_at',starts_at,'status',status,'student_name',student_name) order by pos)
  filter(where pos<=p_offset+25),'[]'::jsonb),count(*)>25 into items,has_more from page;
 return jsonb_build_object('appointments',items,'has_more',has_more,
  'server_now',as_of,'time_zone',schools_private.planning_zone(p_school_id));
end $$;
revoke all on function public.schools_my_teacher_appointments(uuid,text,integer) from public,anon,authenticated,service_role;
grant execute on function public.schools_my_teacher_appointments(uuid,text,integer) to authenticated;

commit;
