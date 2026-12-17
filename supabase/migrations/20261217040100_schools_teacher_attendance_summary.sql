begin;
create function public.schools_my_teacher_attendance_summary(p_school_id uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare actor uuid:=auth.uid(); today date;
begin
 if actor is null or not coalesce(schools_private.has_role(p_school_id,array['teacher']::public.school_role[]),false) then
  raise exception 'Teacher attendance access required' using errcode='42501';
 end if;
 today:=(statement_timestamp() at time zone schools_private.planning_zone(p_school_id))::date;
 return (select coalesce(jsonb_agg(to_jsonb(results) order by results.month desc),'[]'::jsonb)
 from (
  select date_trunc('month',a.work_date::timestamp)::date as month,
   count(*) filter(where a.status='present') present,
   count(*) filter(where a.status='absent') absent,
   count(*) filter(where a.status='paid_leave') paid_leave,
   count(*) filter(where a.status='unpaid_leave') unpaid_leave,
   count(*) filter(where a.status='holiday') holiday
  from schools_private.employee_attendance a
  where a.school_id=p_school_id and a.employee_id=actor and a.work_date<=today
   and a.work_date>=(date_trunc('month',today::timestamp)-interval '5 months')::date
  group by 1
 ) results);
end $$;
revoke all on function public.schools_my_teacher_attendance_summary(uuid) from public,anon,authenticated,service_role;
grant execute on function public.schools_my_teacher_attendance_summary(uuid) to authenticated;
notify pgrst,'reload schema';
commit;
