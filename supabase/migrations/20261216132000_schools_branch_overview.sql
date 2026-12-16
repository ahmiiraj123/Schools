-- Attendance is recorded per student/day, with branch derived from current enrollment.
-- The seven-day series contains today and the six prior UTC dates. An unmarked
-- day has null status counts (not zero absences or inferred absences).
create function public.schools_branch_overview(p_school_id uuid,p_branch_id uuid)
returns jsonb language plpgsql stable security invoker set search_path='' as $$
declare
 v_branch_name text;
 v_today date := (statement_timestamp() at time zone 'UTC')::date;
 v_result jsonb;
begin
 if not schools_private.has_role(p_school_id,array['owner','administrator']::public.school_role[]) then
  raise exception 'School owner or administrator access required' using errcode='42501';
 end if;
 select b.name into v_branch_name from public.school_branches b
 where b.school_id=p_school_id and b.id=p_branch_id;
 if not found then
  raise exception 'Branch is not available in this school' using errcode='42501';
 end if;
 with classes as materialized (
   select c.id,c.name from public.school_classes c where c.school_id=p_school_id and c.branch_id=p_branch_id
 ), roster as materialized (
   select s.id,s.student_number,s.display_name,c.name as class_name
   from public.school_students s join classes c on c.id=s.class_id
   where s.school_id=p_school_id
 ), totals as (
   select (select count(*) from classes) class_count,(select count(*) from roster) student_count
 ), marks as materialized (
   select a.student_id,a.day,a.status
   from public.school_attendance a join roster r on r.id=a.student_id
   where a.school_id=p_school_id and a.day between v_today-6 and v_today
 ), daily as (
   select v_today-g.offset_day as day,count(m.student_id) as marked,
   count(*) filter(where m.status='present') as present,count(*) filter(where m.status='absent') as absent,
   count(*) filter(where m.status='late') as late,count(*) filter(where m.status='excused') as excused
   from generate_series(0,6) as g(offset_day)
   left join marks m on m.day=v_today-g.offset_day
   group by 1
 ), absence_notices as (
   select r.student_number,r.display_name,r.class_name
   from roster r join marks m on m.student_id=r.id and m.day=v_today and m.status='absent'
   order by r.student_number,r.id limit 20
 )
 select jsonb_build_object(
   'branch_name',v_branch_name,'students',t.student_count,'classes',t.class_count,
   'today',jsonb_build_object('date',d.day,'present',d.present,'absent',d.absent,'late',d.late,
      'excused',d.excused,'unmarked',t.student_count-d.marked),
   'week',(select jsonb_agg(jsonb_build_object('date',w.day,
     'present',case when w.marked>0 then w.present end,
     'absent',case when w.marked>0 then w.absent end,
     'late',case when w.marked>0 then w.late end,
     'excused',case when w.marked>0 then w.excused end,
     'marked',w.marked,'unmarked',t.student_count-w.marked,
     'complete',t.student_count>0 and t.student_count=w.marked) order by w.day) from daily w),
   'absent',(select coalesce(jsonb_agg(to_jsonb(n) order by n.student_number),'[]'::jsonb) from absence_notices n)
 ) into v_result from daily d cross join totals t where d.day=v_today;
 return v_result;
end $$;
revoke all on function public.schools_branch_overview(uuid,uuid) from public,anon,authenticated;
grant execute on function public.schools_branch_overview(uuid,uuid) to authenticated;
