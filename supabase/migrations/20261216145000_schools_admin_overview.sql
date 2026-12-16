begin;
create function public.schools_admin_overview(p_school_id uuid,p_branch_id uuid default null)
returns jsonb language plpgsql stable security invoker set search_path to '' as $$
declare zone text; today date; result jsonb;
begin
 if not coalesce(schools_private.has_role(p_school_id,array['owner','administrator']::public.school_role[]),false) then
  raise exception 'School owner or administrator access required' using errcode='42501';
 end if;
 if p_branch_id is not null and not exists(select 1 from public.school_branches where school_id=p_school_id and id=p_branch_id) then
  raise exception 'Branch is not available in this school' using errcode='42501';
 end if;
 select s.timezone into zone from public.school_settings s where s.school_id=p_school_id;
 if zone is null or not exists(select 1 from pg_timezone_names n where n.name=zone) then zone:='UTC'; end if;
 today:=(statement_timestamp() at time zone zone)::date;
 with branches as materialized (
  select id,name from public.school_branches where school_id=p_school_id and (p_branch_id is null or id=p_branch_id)
 ), classes as materialized (
  select c.id,c.name,c.branch_id,b.name as branch_name from public.school_classes c join branches b on b.id=c.branch_id where c.school_id=p_school_id
 ), roster as materialized (
  select s.id,s.display_name,s.student_number,c.name as class_name,c.branch_id,c.branch_name
  from public.school_students s join classes c on c.id=s.class_id where s.school_id=p_school_id
 ), attendance as materialized (
  select m.student_id,m.day,m.status,r.branch_id
  from public.school_attendance m join roster r on r.id=m.student_id where m.school_id=p_school_id and m.day between today-6 and today
 ), daily as (
  select today-ord as day,count(m.student_id) as marked,
  count(*) filter(where m.status='present') as present,count(*) filter(where m.status='late') as late,
  count(*) filter(where m.status='absent') as absent,count(*) filter(where m.status='excused') as excused
  from generate_series(0,6) ord left join attendance m on m.day=today-ord group by 1
 ), branch_classes as (
  select branch_id,count(*) n from classes group by 1
 ), branch_students as (
  select branch_id,count(*) n from roster group by 1
 ), branch_attendance as (
  select branch_id,count(*) as marked,count(*) filter(where status in ('present','late')) as attending,count(*) filter(where status='absent') as absent
  from attendance where day=today group by 1
 ), applications as materialized (
  select a.branch_id,a.stage from public.school_admissions a join branches b on b.id=a.branch_id where a.school_id=p_school_id
 ), branch_applications as (
  select branch_id,count(*) filter(where stage in ('enquiry','applied','interview','approved')) as open from applications group by 1
 ), totals as (
  select (select count(*) from classes) classes,(select count(*) from roster) students,(select count(*) from branches) branches
 ), comparison as (
  select b.id,b.name,coalesce(c.n,0) classes,coalesce(s.n,0) students,coalesce(a.marked,0) marked,
  coalesce(a.attending,0) attending,coalesce(a.absent,0) absent, greatest(0,coalesce(s.n,0)-coalesce(a.marked,0)) unmarked,coalesce(p.open,0) open_applications
  from branches b left join branch_classes c on c.branch_id=b.id left join branch_students s on s.branch_id=b.id
  left join branch_attendance a on a.branch_id=b.id left join branch_applications p on p.branch_id=b.id
 ), absences as (
  select r.display_name,r.student_number,r.class_name,r.branch_name from roster r join attendance m on m.student_id=r.id and m.day=today
  where m.status='absent' order by r.branch_name,r.class_name,r.display_name,r.id limit 20
 ), upcoming as (
  select c.name as class_name,c.branch_name,s.name as subject,l.room,l.begins_at,l.ends_at
  from public.school_lessons l join classes c on c.id=l.class_id join public.school_subjects s on s.school_id=l.school_id and s.id=l.subject_id
  where l.school_id=p_school_id and l.ends_at>statement_timestamp() and l.begins_at<statement_timestamp()+interval '7 days'
  order by l.begins_at,l.id limit 6
 ), app_counts as (
  select count(*) filter(where stage='enquiry') inquiry,count(*) filter(where stage='applied') applied,
  count(*) filter(where stage='interview') interview,count(*) filter(where stage='approved') accepted,
  count(*) filter(where stage='rejected') rejected,count(*) filter(where stage='enrolled') enrolled,
  count(*) filter(where stage in ('enquiry','applied','interview','approved')) open from applications
 )
 select jsonb_build_object('scope',case when p_branch_id is null then 'all' else 'branch' end,
   'branch_name',(select name from branches where id=p_branch_id),'time_zone',zone,
   'totals',to_jsonb(t),'date',today,
   'today',to_jsonb(d)||jsonb_build_object('unmarked',greatest(0,t.students-d.marked)),
   'week',(select jsonb_agg(to_jsonb(w)||jsonb_build_object('unmarked',greatest(0,t.students-w.marked)) order by w.day) from daily w),
   'admissions',(select to_jsonb(p) from app_counts p),
   'branches',case when p_branch_id is null then (select coalesce(jsonb_agg(to_jsonb(c) order by c.name,c.id),'[]') from comparison c) else '[]'::jsonb end,
   'absent',(select coalesce(jsonb_agg(to_jsonb(a) order by a.branch_name,a.class_name,a.display_name),'[]') from absences a),
   'upcoming',(select coalesce(jsonb_agg(to_jsonb(u) order by u.begins_at),'[]') from upcoming u)
 ) into result from totals t cross join daily d where d.day=today;
 return result;
end $$;
revoke all on function public.schools_admin_overview(uuid,uuid) from public,anon;
grant execute on function public.schools_admin_overview(uuid,uuid) to authenticated;
commit;
