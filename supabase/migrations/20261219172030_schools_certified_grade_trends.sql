begin;
-- No legacy naming inference and no writes to exams or result records.
create table schools_private.grade_trend_series (
 school_id uuid not null,
 id uuid not null default gen_random_uuid(),
 class_id uuid not null,
 subject_id uuid not null,
 title text not null check(char_length(btrim(title)) between 1 and 100),
 rubric_version text not null check(char_length(btrim(rubric_version)) between 1 and 100),
 threshold integer not null default 15 check(threshold=15),
 certified_by uuid references auth.users(id) on delete set null,
 certified_at timestamptz not null default statement_timestamp(),
 disabled_by uuid references auth.users(id) on delete set null,
 disabled_at timestamptz,
 primary key(school_id,id),
 foreign key(school_id,class_id) references public.school_classes(school_id,id) on delete cascade,
 foreign key(school_id,subject_id) references public.school_subjects(school_id,id) on delete cascade
);
create unique index grade_trend_active_rubric
 on schools_private.grade_trend_series(school_id,class_id,subject_id,lower(rubric_version))
 where disabled_at is null;
create table schools_private.grade_trend_papers (
 school_id uuid not null,
 series_id uuid not null,
 paper_id uuid not null,
 sat_at timestamptz not null,
 released_at timestamptz not null,
 primary key(school_id,series_id,paper_id),
 unique(school_id,series_id,sat_at),
 foreign key(school_id,series_id) references schools_private.grade_trend_series(school_id,id) on delete cascade
);
-- Paper references are snapshots, not FKs: removing an exam must not be
-- blocked by the optional review panel, but it disables that series' preview.
alter table schools_private.grade_trend_series enable row level security;
alter table schools_private.grade_trend_papers enable row level security;
revoke all on schools_private.grade_trend_series,schools_private.grade_trend_papers from public,anon,authenticated,service_role;

create function schools_private.grade_trend_manager(t uuid) returns boolean language sql stable set search_path='' as $$
 select coalesce(schools_private.has_role(t,array['owner','administrator','principal','vice_principal']::public.school_role[]),false)
$$;

create function schools_private.grade_trend_certifier(t uuid) returns boolean language sql stable set search_path='' as $$
 select coalesce(schools_private.has_role(t,array['owner','administrator']::public.school_role[]),false)
$$;

create function schools_private.grade_trend_teacher(t uuid,c uuid,subject uuid,u uuid)
returns boolean language sql stable set search_path='' as $$
 select u is not null and u=auth.uid()
 and coalesce(schools_private.has_role(t,array['teacher']::public.school_role[]),false)
 and not exists(select from schools_private.teacher_panel_preferences p
  where p.school_id=t and p.teacher_user_id=u and not(array['attendance','exams']::text[] <@ p.panels))
 and (c is null or exists(select from public.school_teacher_subjects l
  where l.school_id=t and l.class_id=c and (subject is null or l.subject_id=subject) and l.teacher_user_id=u))
$$;

create function schools_private.grade_trend_released_paper(t uuid,c uuid,sub uuid)
returns table(id uuid,name text,scheduled_at timestamptz,results_published_at timestamptz)
language sql stable set search_path='' as $$
 select e.id,e.name,e.scheduled_at,e.results_published_at
 from public.school_exams e
 where e.school_id=t and e.class_id=c and (sub is null or e.subject_id=sub)
  and e.published and e.results_published_at>=e.scheduled_at and e.results_published_at<=statement_timestamp()
  and isfinite(e.scheduled_at) and isfinite(e.results_published_at)
  and not exists(select from public.school_exam_result_reviews r
    where r.school_id=t and r.paper_id=e.id and r.state<>'approved')
  and exists(select from public.school_exam_results r
    where r.school_id=t and r.exam_id=e.id and r.class_id=c)
$$;
revoke all on function schools_private.grade_trend_manager(uuid),schools_private.grade_trend_certifier(uuid),
 schools_private.grade_trend_teacher(uuid,uuid,uuid,uuid),
 schools_private.grade_trend_released_paper(uuid,uuid,uuid) from public,anon,authenticated,service_role;

create function public.schools_grade_trend_workspace(
 p_school_id uuid,p_class_id uuid default null,p_subject_id uuid default null,p_branch_id uuid default null
) returns jsonb language plpgsql stable security definer set search_path='' as $$
declare actor uuid:=auth.uid(); manage boolean:=schools_private.grade_trend_manager(p_school_id);
 editor boolean:=schools_private.grade_trend_certifier(p_school_id); zone text;
begin
 if not (manage or schools_private.grade_trend_teacher(p_school_id,p_class_id,p_subject_id,actor)) then
  raise exception 'Grade trend review is not available' using errcode='42501';
 end if;
 if p_class_id is null then
  return jsonb_build_object('can_certify',editor,'classes',coalesce((
   select jsonb_agg(jsonb_build_object('id',c.id,'name',c.name,'year',c.academic_year) order by c.name,c.academic_year,c.id)
   from public.school_classes c where c.school_id=p_school_id and (p_branch_id is null or c.branch_id=p_branch_id)
    and (manage or schools_private.grade_trend_teacher(p_school_id,c.id,null,actor))
  ),'[]'::jsonb));
 end if;
 if not exists(select from public.school_classes c where c.school_id=p_school_id and c.id=p_class_id and
   (p_branch_id is null or c.branch_id=p_branch_id)) then
  raise exception 'Grade trend review is not available' using errcode='42501';
 end if;
 zone:=schools_private.planning_zone(p_school_id);
 return jsonb_build_object(
  'can_certify',editor,
  'subjects',case when editor then coalesce((
   select jsonb_agg(jsonb_build_object('id',s.id,'name',s.name) order by s.name,s.id)
   from public.school_subjects s where s.school_id=p_school_id and exists(
    select from public.school_exams e join schools_private.grade_trend_released_paper(p_school_id,p_class_id,null) p on p.id=e.id
    where e.school_id=p_school_id and e.class_id=p_class_id and e.subject_id=s.id)
   ),'[]'::jsonb) else '[]'::jsonb end,
  'papers',case when editor and p_subject_id is not null then coalesce((
   select jsonb_agg(to_jsonb(p)||jsonb_build_object('school_date',(p.scheduled_at at time zone zone)::date) order by p.scheduled_at desc,p.id)
   from (select * from schools_private.grade_trend_released_paper(p_school_id,p_class_id,p_subject_id)
         order by scheduled_at desc,id limit 60) p
   ),'[]'::jsonb) else '[]'::jsonb end,
  'series',coalesce((
   select jsonb_agg(jsonb_build_object('id',s.id,'title',s.title,'rubric_version',s.rubric_version,'subject',sub.name)
    order by lower(s.title),s.id)
   from schools_private.grade_trend_series s join public.school_subjects sub on sub.school_id=s.school_id and sub.id=s.subject_id
   where s.school_id=p_school_id and s.class_id=p_class_id and s.disabled_at is null
    and (p_subject_id is null or s.subject_id=p_subject_id)
    and (manage or schools_private.grade_trend_teacher(p_school_id,s.class_id,s.subject_id,actor))
   ),'[]'::jsonb));
end $$;

create function public.schools_grade_trend_certify(
 p_school_id uuid,p_class_id uuid,p_subject_id uuid,p_title text,p_rubric_version text,
 p_paper_ids uuid[],p_certified boolean
) returns jsonb language plpgsql volatile security definer set search_path='' as $$
declare actor uuid:=auth.uid(); paper_count integer; date_count integer; span interval; created uuid; zone text;
begin
 if not schools_private.grade_trend_certifier(p_school_id)
  or not exists(select from public.school_classes c where c.school_id=p_school_id and c.id=p_class_id)
  or not exists(select from public.school_subjects s where s.school_id=p_school_id and s.id=p_subject_id) then
  raise exception 'Grade trend review is not available' using errcode='42501';
 end if;
 if p_certified is distinct from true or coalesce(char_length(btrim(p_title)),0) not between 1 and 100
  or coalesce(char_length(btrim(p_rubric_version)),0) not between 1 and 100
  or coalesce(array_ndims(p_paper_ids),0)<>1 or coalesce(cardinality(p_paper_ids),0) not between 3 and 8
  or cardinality(p_paper_ids)<>(select count(distinct id) from unnest(p_paper_ids) as t(id)) then
  raise exception 'Explicitly certify 3–8 unique papers and enter a rubric version' using errcode='22023';
 end if;
 -- Lock the source papers while verifying the exact publication epoch.
 perform 1 from public.school_exams e where e.school_id=p_school_id and e.id=any(p_paper_ids)
  order by e.id for update;
 zone:=schools_private.planning_zone(p_school_id);
 select count(*),count(distinct (e.scheduled_at at time zone zone)::date),max(e.scheduled_at)-min(e.scheduled_at)
 into paper_count,date_count,span
 from schools_private.grade_trend_released_paper(p_school_id,p_class_id,p_subject_id) e
 where e.id=any(p_paper_ids);
 if paper_count<>cardinality(p_paper_ids) or date_count<>paper_count or span>interval '120 days' then
  raise exception 'Choose released papers on distinct dates within 120 days in the same class and subject' using errcode='22023';
 end if;
 if exists(select from schools_private.grade_trend_papers p
  join schools_private.grade_trend_series s on s.school_id=p.school_id and s.id=p.series_id and s.disabled_at is null
  where p.school_id=p_school_id and p.paper_id=any(p_paper_ids)) then
  raise exception 'A selected paper already belongs to an active review series' using errcode='23505';
 end if;
 insert into schools_private.grade_trend_series(school_id,class_id,subject_id,title,rubric_version,certified_by)
 values(p_school_id,p_class_id,p_subject_id,btrim(p_title),btrim(p_rubric_version),actor) returning id into created;
 insert into schools_private.grade_trend_papers(school_id,series_id,paper_id,sat_at,released_at)
 select p_school_id,created,e.id,e.scheduled_at,e.results_published_at
 from schools_private.grade_trend_released_paper(p_school_id,p_class_id,p_subject_id) e where e.id=any(p_paper_ids);
 insert into schools_private.audit_log(school_id,actor_id,action,target_id)
 values(p_school_id,actor,'grade_trend.series_certified',created);
 return jsonb_build_object('id',created,'threshold',15);
end $$;

create function public.schools_grade_trend_preview(
 p_school_id uuid,p_series_id uuid,p_branch_id uuid default null,p_offset integer default 0
) returns jsonb language plpgsql stable security definer set search_path='' as $$
declare actor uuid:=auth.uid(); chosen schools_private.grade_trend_series%rowtype; result jsonb; zone text;
begin
 select s.* into chosen from schools_private.grade_trend_series s
 join public.school_classes c on c.school_id=s.school_id and c.id=s.class_id
 where s.school_id=p_school_id and s.id=p_series_id and s.disabled_at is null
  and (p_branch_id is null or c.branch_id=p_branch_id);
 if not found or not (schools_private.grade_trend_manager(p_school_id) or
  schools_private.grade_trend_teacher(p_school_id,chosen.class_id,chosen.subject_id,actor)) then
  raise exception 'Grade trend review is not available' using errcode='42501';
 end if;
 if p_offset is null or not(p_offset between 0 and 30000) then
  raise exception 'Invalid page' using errcode='22023';
 end if;
 if exists(select from schools_private.grade_trend_papers x
   left join schools_private.grade_trend_released_paper(p_school_id,chosen.class_id,chosen.subject_id) e
    on e.id=x.paper_id and e.scheduled_at=x.sat_at and e.results_published_at=x.released_at
   where x.school_id=p_school_id and x.series_id=p_series_id and e.id is null)
  or (select count(*) from schools_private.grade_trend_papers x where x.school_id=p_school_id and x.series_id=p_series_id)<3 then
  return jsonb_build_object('state','papers_changed','rows','[]'::jsonb);
 end if;
 zone:=schools_private.planning_zone(p_school_id);
 with source as materialized (
  select x.paper_id,x.sat_at,e.name from schools_private.grade_trend_papers x
  join public.school_exams e on e.school_id=x.school_id and e.id=x.paper_id
  where x.school_id=p_school_id and x.series_id=p_series_id
  order by x.sat_at desc limit 3
 ), complete as materialized (
  select s.id as student_id,s.display_name,array_agg(r.score_percent order by p.sat_at) as scores
  from source p join public.school_exam_results r on r.school_id=p_school_id and r.exam_id=p.paper_id and r.class_id=chosen.class_id
  join public.school_students s on s.school_id=r.school_id and s.class_id=chosen.class_id and s.id=r.student_id
  -- This scheme cannot distinguish a real zero from an absence entered as
  -- zero. Conservatively omit such triples; never fill a missing mark.
  where r.score_percent>0 group by s.id,s.display_name having count(*)=3
 ), matches as (
  select x.* from complete x
  where x.scores[1]>x.scores[2] and x.scores[2]>x.scores[3] and x.scores[1]-x.scores[3]>=chosen.threshold
  order by lower(x.display_name),x.student_id offset p_offset limit 31
 ), indexed as (
  select x.*,row_number() over(order by lower(x.display_name),x.student_id) as n from matches x
 )
 select jsonb_build_object(
  'state','ready','title',chosen.title,'rubric_version',chosen.rubric_version,'threshold',chosen.threshold,
  'papers',(select jsonb_agg(jsonb_build_object('name',q.name,'school_date',(q.sat_at at time zone zone)::date) order by q.sat_at) from source q),
  'complete_students',(select count(*) from complete),'has_more',count(*)>30,
  'rows',coalesce(jsonb_agg(jsonb_build_object('student_id',x.student_id,'student_name',x.display_name,
    'scores',to_jsonb(x.scores),'drop_points',x.scores[1]-x.scores[3]) order by x.n) filter(where x.n<=30),'[]'::jsonb)
 ) into result from indexed x;
 return result;
end $$;

create function public.schools_grade_trend_disable(p_school_id uuid,p_series_id uuid)
returns jsonb language plpgsql volatile security definer set search_path='' as $$
declare actor uuid:=auth.uid();
begin
 if not schools_private.grade_trend_certifier(p_school_id) then
  raise exception 'Grade trend review is not available' using errcode='42501';
 end if;
 update schools_private.grade_trend_series set disabled_by=actor,disabled_at=statement_timestamp()
 where school_id=p_school_id and id=p_series_id and disabled_at is null;
 if not found then raise exception 'Grade trend review is not available' using errcode='42501'; end if;
 insert into schools_private.audit_log(school_id,actor_id,action,target_id)
 values(p_school_id,actor,'grade_trend.series_disabled',p_series_id);
 return jsonb_build_object('state','disabled');
end $$;

revoke all on function public.schools_grade_trend_workspace(uuid,uuid,uuid,uuid),
 public.schools_grade_trend_certify(uuid,uuid,uuid,text,text,uuid[],boolean),
 public.schools_grade_trend_preview(uuid,uuid,uuid,integer),public.schools_grade_trend_disable(uuid,uuid)
 from public,anon,authenticated,service_role;
grant execute on function public.schools_grade_trend_workspace(uuid,uuid,uuid,uuid),
 public.schools_grade_trend_certify(uuid,uuid,uuid,text,text,uuid[],boolean),
 public.schools_grade_trend_preview(uuid,uuid,uuid,integer),public.schools_grade_trend_disable(uuid,uuid) to authenticated;
commit;
