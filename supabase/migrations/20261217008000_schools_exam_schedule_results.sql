begin;

alter table public.school_exams add column schedule_published_at timestamptz,
 add column results_published_at timestamptz;
create index school_exam_schedule_feed on public.school_exams(school_id,scheduled_at,id);
create policy published_exam_dates_read on public.school_exams for select to authenticated
 using(schedule_published_at is not null and schools_private.academic_read_class(school_id,class_id));

create function schools_private.stamp_exam_publication()
returns trigger language plpgsql set search_path='' as $$
begin
 if new.published and (tg_op='INSERT' or not old.published) then
  new.results_published_at:=statement_timestamp();
 elsif not new.published then
  new.results_published_at:=null;
 elsif tg_op='UPDATE' then
  new.results_published_at:=old.results_published_at;
 end if;
 if new.schedule_published_at is not null then
  if tg_op='INSERT' or old.schedule_published_at is null then
   new.schedule_published_at:=statement_timestamp();
  else
   new.schedule_published_at:=old.schedule_published_at;
  end if;
 end if;
 return new;
end $$;
revoke all on function schools_private.stamp_exam_publication() from public,anon,authenticated;
create trigger stamp_exam_publication before insert or update on public.school_exams
 for each row execute function schools_private.stamp_exam_publication();

create function schools_private.publish_exam_dates(p_school_id uuid,p_branch_id uuid,p_exam_id uuid,p_legacy boolean)
returns integer language plpgsql security definer set search_path='' as $$
declare n int; zone text; local_today date;
begin
 if not coalesce(schools_private.academic_lead(p_school_id),false) then
  raise exception 'Exam management access required' using errcode='42501';end if;
 zone:=schools_private.planning_zone(p_school_id);
 local_today:=(statement_timestamp() at time zone zone)::date;
 update public.school_exams e set schedule_published_at=statement_timestamp()
 from public.school_classes c
 where e.school_id=p_school_id and c.school_id=e.school_id and c.id=e.class_id
  and (p_branch_id is null or c.branch_id=p_branch_id)
  and (case when p_legacy then e.group_id is null and e.id=p_exam_id else e.group_id=p_exam_id end)
  and e.schedule_published_at is null and e.scheduled_at>=(local_today::timestamp at time zone zone);
 get diagnostics n=row_count;
 return n;
end $$;
revoke all on function schools_private.publish_exam_dates(uuid,uuid,uuid,boolean) from public,anon,authenticated;
grant execute on function schools_private.publish_exam_dates(uuid,uuid,uuid,boolean) to authenticated;
create function public.schools_publish_exam_dates(p_school_id uuid,p_branch_id uuid,p_exam_id uuid,p_legacy boolean default false)
returns integer language sql security invoker set search_path='' as $$
 select schools_private.publish_exam_dates(p_school_id,p_branch_id,p_exam_id,p_legacy)
$$;
revoke all on function public.schools_publish_exam_dates(uuid,uuid,uuid,boolean) from public,anon,authenticated;
grant execute on function public.schools_publish_exam_dates(uuid,uuid,uuid,boolean) to authenticated;

create function schools_private.exam_teacher_can_manage(p_school uuid,p_class uuid,p_subject uuid)
returns boolean language sql stable security definer set search_path='' as $$
 select coalesce(schools_private.has_role(p_school,array['teacher']::public.school_role[]),false)
  and not exists(select from schools_private.teacher_panel_preferences x where x.school_id=p_school
   and x.teacher_user_id=(select auth.uid()) and not ('exams'=any(x.panels)))
  and exists(select from public.school_teacher_subjects x
   where x.school_id=p_school and x.class_id=p_class and x.subject_id=p_subject and x.teacher_user_id=(select auth.uid()))
$$;
revoke all on function schools_private.exam_teacher_can_manage(uuid,uuid,uuid) from public,anon,authenticated;
grant execute on function schools_private.exam_teacher_can_manage(uuid,uuid,uuid) to authenticated;

create table public.school_exam_result_reviews(
 school_id uuid not null, paper_id uuid not null, state text not null check(state in ('draft','pending','approved')),
 submitted_at timestamptz, submitted_by uuid, approved_at timestamptz, approved_by uuid,
 primary key(school_id,paper_id),foreign key(school_id,paper_id) references public.school_exams(school_id,id)
);
alter table public.school_exam_result_reviews enable row level security;
revoke all on public.school_exam_result_reviews from public,anon,authenticated;
grant select(school_id,paper_id,state,submitted_at) on public.school_exam_result_reviews to authenticated;
create policy exam_result_review_read on public.school_exam_result_reviews for select to authenticated using (
 schools_private.academic_lead(school_id) or exists(select from public.school_exams e
  where e.school_id=school_exam_result_reviews.school_id and e.id=school_exam_result_reviews.paper_id
  and schools_private.exam_teacher_can_manage(e.school_id,e.class_id,e.subject_id))
);

create function schools_private.require_exam_owner_approval()
returns trigger language plpgsql security definer set search_path='' as $$
declare review_state text;
begin
 if new.published and not old.published then
  select r.state into review_state from public.school_exam_result_reviews r where r.school_id=new.school_id and r.paper_id=new.id for update;
  if found then
   if not coalesce(schools_private.has_role(new.school_id,array['owner']::public.school_role[]),false) or review_state<>'pending' then
    raise exception 'The school owner must approve submitted teacher marks before publishing' using errcode='42501';end if;
   update public.school_exam_result_reviews set state='approved',approved_at=statement_timestamp(),approved_by=auth.uid()
    where school_id=new.school_id and paper_id=new.id;
  end if;
 end if;
 if old.published and not new.published and exists(select from public.school_exam_result_reviews r where r.school_id=new.school_id and r.paper_id=new.id and r.state='approved') then
  raise exception 'Approved results cannot be unpublished here' using errcode='55000';end if;
 return new;
end $$;
revoke all on function schools_private.require_exam_owner_approval() from public,anon,authenticated;
create trigger require_exam_owner_approval before update on public.school_exams for each row execute function schools_private.require_exam_owner_approval();

create function schools_private.lock_submitted_exam_marks()
returns trigger language plpgsql security definer set search_path='' as $$
begin
 perform 1 from public.school_exams e where e.school_id=new.school_id and e.id=new.exam_id for update;
 if exists(select from public.school_exam_result_reviews r where r.school_id=new.school_id and r.paper_id=new.exam_id and r.state in ('pending','approved')) then
  raise exception 'These marks are locked for owner review or already approved' using errcode='55000';end if;
 return new;
end $$;
revoke all on function schools_private.lock_submitted_exam_marks() from public,anon,authenticated;
create trigger lock_submitted_exam_marks before insert or update on public.school_exam_results for each row execute function schools_private.lock_submitted_exam_marks();

create function schools_private.exam_review_action(p_school_id uuid,p_branch_id uuid,p_paper_id uuid,p_action text,p_input jsonb)
returns boolean language plpgsql security definer set search_path='' as $$
declare p public.school_exams%rowtype; owner_ok boolean; teacher_ok boolean; review_state text; student_key uuid; mark numeric;
begin
 if p_action not in ('save_mark','submit','approve','return') or p_action is null or
    jsonb_typeof(p_input) is distinct from 'object' or pg_column_size(p_input)>4000 then
  raise exception 'Invalid exam review request' using errcode='22023';end if;
 select e.* into p from public.school_exams e join public.school_classes c on c.school_id=e.school_id and c.id=e.class_id
 where e.school_id=p_school_id and e.id=p_paper_id and (p_branch_id is null or c.branch_id=p_branch_id) for update of e;
 if not found then raise exception 'Exam paper is not available' using errcode='42501';end if;
 owner_ok:=coalesce(schools_private.has_role(p_school_id,array['owner']::public.school_role[]),false);
 teacher_ok:=coalesce(schools_private.exam_teacher_can_manage(p_school_id,p.class_id,p.subject_id),false);
 if not (case when p_action in ('approve','return') then owner_ok else teacher_ok end) then
  raise exception 'You do not have access to change these results' using errcode='42501';end if;
 if p.published then raise exception 'These results are already published' using errcode='55000';end if;
 select r.state into review_state from public.school_exam_result_reviews r where r.school_id=p_school_id and r.paper_id=p_paper_id for update;

 if p_action='save_mark' then
  if review_state in ('pending','approved') then raise exception 'These marks are locked for review' using errcode='55000';end if;
  student_key:=(p_input->>'student_id')::uuid;
  mark:=(p_input->>'score_percent')::numeric;
  if mark is null or mark not between 0 and 100 or round(mark,2)<>mark or not exists(
   select from public.school_students st where st.school_id=p_school_id and st.id=student_key and st.class_id=p.class_id)
  then raise exception 'Choose an enrolled student and enter a valid percentage' using errcode='22023';end if;
  insert into public.school_exam_result_reviews(school_id,paper_id,state) values(p_school_id,p_paper_id,'draft') on conflict do nothing;
  insert into public.school_exam_results(school_id,class_id,exam_id,student_id,score_percent)
   values(p_school_id,p.class_id,p_paper_id,student_key,mark)
   on conflict(school_id,exam_id,student_id) do update set score_percent=excluded.score_percent;
 elsif p_action='submit' then
  if review_state='pending' then return true;end if;
  if not exists(select from public.school_exam_results where school_id=p_school_id and exam_id=p_paper_id) then
   raise exception 'Record at least one mark before submitting results' using errcode='22023';end if;
  insert into public.school_exam_result_reviews(school_id,paper_id,state,submitted_at,submitted_by)
   values(p_school_id,p_paper_id,'pending',statement_timestamp(),auth.uid())
   on conflict(school_id,paper_id) do update set state='pending',submitted_at=excluded.submitted_at,submitted_by=excluded.submitted_by;
 elsif review_state is distinct from 'pending' then
  raise exception 'There are no submitted marks to review' using errcode='55000';
 elsif p_action='approve' then
  update public.school_exams set published=true where school_id=p_school_id and id=p_paper_id;
 else
  update public.school_exam_result_reviews set state='draft',submitted_at=null,submitted_by=null where school_id=p_school_id and paper_id=p_paper_id;
 end if;
 return true;
end $$;
revoke all on function schools_private.exam_review_action(uuid,uuid,uuid,text,jsonb) from public,anon,authenticated;
grant execute on function schools_private.exam_review_action(uuid,uuid,uuid,text,jsonb) to authenticated;
create function public.schools_exam_review_action(p_school_id uuid,p_branch_id uuid,p_paper_id uuid,p_action text,p_input jsonb default '{}'::jsonb)
returns boolean language sql security invoker set search_path='' as $$
 select schools_private.exam_review_action(p_school_id,p_branch_id,p_paper_id,p_action,p_input)
$$;
revoke all on function public.schools_exam_review_action(uuid,uuid,uuid,text,jsonb) from public,anon,authenticated;
grant execute on function public.schools_exam_review_action(uuid,uuid,uuid,text,jsonb) to authenticated;

create function public.schools_exam_feed(p_school_id uuid,p_branch_id uuid,p_view text,p_limit int default 31,p_offset int default 0)
returns jsonb language sql stable security invoker set search_path='' as $$
 with ctx as (
  select schools_private.planning_zone(p_school_id) as zone
 ), papers as (
  select e.id,e.class_id,e.group_id,e.subject_id,e.name,e.scheduled_at,e.published,
   coalesce(e.results_published_at,e.scheduled_at) result_date,
   e.schedule_published_at is not null or (e.group_id is null and e.published) as date_visible,
   (e.scheduled_at at time zone ctx.zone)::date paper_day,(statement_timestamp() at time zone ctx.zone)::date today,
   ctx.zone,coalesce(s.name,'Subject') subject,coalesce(c.name,'Previous class') class_name,
   g.created_at group_created,coalesce(g.name,e.name) exam_name, rv.state review_state,rv.submitted_at,
   schools_private.exam_teacher_can_manage(e.school_id,e.class_id,e.subject_id) teacher_can_mark
  from public.school_exams e cross join ctx
  left join public.school_classes c on c.school_id=e.school_id and c.id=e.class_id
  left join public.school_subjects s on s.school_id=e.school_id and s.id=e.subject_id
  left join public.school_exam_groups g on g.school_id=e.school_id and g.id=e.group_id
  left join public.school_exam_result_reviews rv on rv.school_id=e.school_id and rv.paper_id=e.id
  where e.school_id=p_school_id and (p_branch_id is null or c.branch_id=p_branch_id)
   and (
    p_view='latest' and (schools_private.academic_lead(p_school_id) or schools_private.exam_teacher_can_manage(e.school_id,e.class_id,e.subject_id))
    or p_view='review' and rv.state='pending' and schools_private.has_role(p_school_id,array['owner']::public.school_role[])
    or p_view='upcoming' and (e.schedule_published_at is not null or (e.group_id is null and e.published))
    or p_view='results' and e.published and exists(
     select from public.school_exam_results r where r.school_id=e.school_id and r.exam_id=e.id)
   )
 ), groups as (
  select coalesce(p.group_id,p.id) id,p.group_id is null legacy,p.class_id,p.class_name,p.exam_name name,
   p.zone as time_zone,
   case when min(p.paper_day)<=p.today then 'ongoing' else 'upcoming' end phase,
   bool_or(p.paper_day>=p.today and not p.date_visible) has_unpublished_dates,
   case when p_view='upcoming' then min(p.scheduled_at) filter(where p.paper_day>=p.today)
     when p_view='results' then max(p.result_date) when p_view='review' then max(p.submitted_at) else coalesce(p.group_created,max(p.scheduled_at)) end sort_at,
   jsonb_agg(jsonb_build_object('id',p.id,'subject_id',p.subject_id,'subject',p.subject,'scheduled_at',p.scheduled_at,
    'published',p.published,'review_state',case when p_view in ('latest','review') then p.review_state end,
    'teacher_can_mark',p_view='latest' and p.teacher_can_mark,'schedule_published',p.date_visible,'result_date',case when p.published then p.result_date end)
    order by p.scheduled_at,p.subject,p.id) papers
  from papers p
  group by 1,2,3,4,5,p.group_created,p.today,p.zone
  having p_view<>'upcoming' or max(p.paper_day)>=p.today
 ), page as (
  select * from groups order by case when p_view='upcoming' then sort_at end asc,
   case when p_view<>'upcoming' then sort_at end desc,id
  limit least(greatest(coalesce(p_limit,31),1),51) offset greatest(coalesce(p_offset,0),0)
 )
 select coalesce(jsonb_agg(to_jsonb(p) order by case when p_view='upcoming' then sort_at end asc,
  case when p_view<>'upcoming' then sort_at end desc,id),'[]'::jsonb) from page p
$$;
revoke all on function public.schools_exam_feed(uuid,uuid,text,int,int) from public,anon,authenticated;
grant execute on function public.schools_exam_feed(uuid,uuid,text,int,int) to authenticated;
commit;
