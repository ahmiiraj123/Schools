begin;

-- One class exam can contain several papers. Existing papers and report-card references stay intact.
create table public.school_exam_groups (
 school_id uuid not null, class_id uuid not null, id uuid not null default gen_random_uuid(),
 name text not null check(length(btrim(name)) between 1 and 100),
 created_at timestamptz not null default statement_timestamp(),
 primary key(school_id,id), unique(school_id,class_id,id),
 foreign key(school_id,class_id) references public.school_classes(school_id,id)
);
alter table public.school_exams add column group_id uuid,
 add constraint exam_group_same_class foreign key(school_id,class_id,group_id) references public.school_exam_groups(school_id,class_id,id),
 add constraint exam_group_one_paper_per_subject unique(school_id,group_id,subject_id);
alter table public.school_exam_groups enable row level security;
revoke all on public.school_exam_groups from public,anon,authenticated;
grant select on public.school_exam_groups to authenticated;
create policy exam_group_read on public.school_exam_groups for select to authenticated using (
 schools_private.academic_lead(school_id) or exists(
  select from public.school_exams e where e.school_id=school_exam_groups.school_id and e.group_id=school_exam_groups.id
 ));
create index exam_group_listing on public.school_exam_groups(school_id,created_at desc,id);

create function public.schools_exam_groups(p_school_id uuid,p_branch_id uuid default null,p_limit int default 31,p_offset int default 0)
returns jsonb language sql stable security invoker set search_path='' as $$
 with papers as materialized (
  select e.id,e.class_id,e.group_id,e.subject_id,e.name,e.scheduled_at,e.published,coalesce(s.name,'Subject') subject,coalesce(c.name,'Previous class') class_name
  from public.school_exams e
  left join public.school_classes c on c.school_id=e.school_id and c.id=e.class_id
  left join public.school_subjects s on s.school_id=e.school_id and s.id=e.subject_id
  where e.school_id=p_school_id and (p_branch_id is null or c.branch_id=p_branch_id)
 ), grouped as (
  select coalesce(p.group_id,p.id) id,p.group_id is null legacy,
   p.class_id,p.class_name,coalesce(g.name,p.name) name,min(p.scheduled_at) first_paper,
   jsonb_agg(jsonb_build_object('id',p.id,'subject_id',p.subject_id,'subject',p.subject,'scheduled_at',p.scheduled_at,'published',p.published)
    order by p.scheduled_at,p.subject,p.id) papers
  from papers p left join public.school_exam_groups g on g.school_id=p_school_id and g.id=p.group_id
  group by 1,2,3,4,5
  order by first_paper desc,id
  limit least(greatest(coalesce(p_limit,31),1),51) offset greatest(coalesce(p_offset,0),0)
 )
 select coalesce(jsonb_agg(to_jsonb(g) order by first_paper desc,id),'[]'::jsonb) from grouped g
$$;
revoke all on function public.schools_exam_groups(uuid,uuid,int,int) from public,anon,authenticated;
grant execute on function public.schools_exam_groups(uuid,uuid,int,int) to authenticated;

create function public.schools_exam_paper_marks(p_school_id uuid,p_paper_id uuid,p_limit int default 51,p_offset int default 0)
returns table(student_id uuid,student_name text,score_percent numeric)
language sql stable security invoker set search_path='' as $$
 select r.student_id, st.display_name, r.score_percent
 from public.school_exam_results r
 left join public.school_students st on st.school_id=r.school_id and st.id=r.student_id
 where r.school_id=p_school_id and r.exam_id=p_paper_id
 order by st.display_name asc nulls last,r.student_id
 limit least(greatest(coalesce(p_limit,51),1),51) offset greatest(coalesce(p_offset,0),0)
$$;
revoke all on function public.schools_exam_paper_marks(uuid,uuid,int,int) from public,anon,authenticated;
grant execute on function public.schools_exam_paper_marks(uuid,uuid,int,int) to authenticated;

create function schools_private.manage_class_exam(p_school_id uuid,p_branch_id uuid,p_action text,p_input jsonb)
returns uuid language plpgsql security definer set search_path='' as $$
declare group_key uuid; class_key uuid; paper_key uuid; student_key uuid; title text; papers jsonb; mark numeric;
 current_paper public.school_exams%rowtype;
begin
 if not coalesce(schools_private.academic_lead(p_school_id),false) then
  raise exception 'Exam management access required' using errcode='42501';end if;
 if p_action not in ('create','add_papers','save_mark','publish') or p_action is null
   or jsonb_typeof(p_input) is distinct from 'object' or pg_column_size(p_input)>32000 then
  raise exception 'Invalid exam request' using errcode='22023';end if;
 if p_action='create' then
  class_key:=(p_input->>'class_id')::uuid;
  title:=btrim(p_input->>'name');
  if title is null or length(title) not between 1 and 100 then raise exception 'Enter an exam name' using errcode='22023';end if;
 elsif p_action='add_papers' then
  select g.id,g.class_id,g.name into group_key,class_key,title from public.school_exam_groups g
   where g.school_id=p_school_id and g.id=(p_input->>'group_id')::uuid for update;
 else
  paper_key:=(p_input->>'paper_id')::uuid;
  select * into current_paper from public.school_exams e where e.school_id=p_school_id and e.id=paper_key for update;
  class_key:=current_paper.class_id;
 end if;
 if not exists(select from public.school_classes c where c.school_id=p_school_id and c.id=class_key
  and (p_branch_id is null or c.branch_id=p_branch_id)) then
  raise exception 'Exam or class is not available in this branch' using errcode='42501';end if;

 if p_action in ('create','add_papers') then
  papers:=p_input->'papers';
  if jsonb_typeof(papers) is distinct from 'array' then raise exception 'Choose at least one subject' using errcode='22023';end if;
  if jsonb_array_length(papers) not between 1 and 50
   or exists(select from jsonb_to_recordset(papers) q(subject_id uuid,scheduled_at timestamptz)
    where q.subject_id is null or q.scheduled_at is null or not isfinite(q.scheduled_at)
      or not exists(select from public.school_class_subjects j where j.school_id=p_school_id and j.class_id=class_key and j.subject_id=q.subject_id))
   or exists(select from jsonb_to_recordset(papers) q(subject_id uuid) group by q.subject_id having count(*)>1) then
   raise exception 'Choose different subjects from this class and enter a date and time for each' using errcode='22023';
  end if;
  if p_action='create' then
   insert into public.school_exam_groups(school_id,class_id,name) values(p_school_id,class_key,title) returning id into group_key;
  elsif exists(select from public.school_exams e join jsonb_to_recordset(papers) q(subject_id uuid) on e.subject_id=q.subject_id
    where e.school_id=p_school_id and e.group_id=group_key) then
   raise exception 'A selected subject is already in this exam' using errcode='23505';
  end if;
  insert into public.school_exams(school_id,class_id,group_id,subject_id,name,scheduled_at,published)
  select p_school_id,class_key,group_key,q.subject_id,title,q.scheduled_at,false
  from jsonb_to_recordset(papers) q(subject_id uuid,scheduled_at timestamptz);
  return group_key;
 end if;
 if p_action='save_mark' then
  student_key:=(p_input->>'student_id')::uuid;
  mark:=(p_input->>'score_percent')::numeric;
  if mark is null or mark not between 0 and 100 or round(mark,2)<>mark then
   raise exception 'Enter a percentage between 0 and 100 with up to two decimal places' using errcode='22023';end if;
  if current_paper.group_id is not null and current_paper.published then
   raise exception 'This subject’s results are already published' using errcode='55000';end if;
  if not exists(select from public.school_students st where st.school_id=p_school_id and st.id=student_key and st.class_id=class_key)
     and not exists(select from public.school_exam_results r where r.school_id=p_school_id and r.exam_id=paper_key and r.student_id=student_key) then
   raise exception 'Select a student in this class' using errcode='22023';end if;
  insert into public.school_exam_results(school_id,class_id,exam_id,student_id,score_percent)
  values(p_school_id,class_key,paper_key,student_key,mark)
  on conflict(school_id,exam_id,student_id) do update set score_percent=excluded.score_percent;
 else
  if current_paper.group_id is not null and not exists(select from public.school_exam_results r where r.school_id=p_school_id and r.exam_id=paper_key) then
   raise exception 'Record marks before publishing this subject’s results' using errcode='22023';end if;
  update public.school_exams set published=true where school_id=p_school_id and id=paper_key and not published;
 end if;
 return paper_key;
end $$;
revoke all on function schools_private.manage_class_exam(uuid,uuid,text,jsonb) from public,anon,authenticated;
grant execute on function schools_private.manage_class_exam(uuid,uuid,text,jsonb) to authenticated;
create function public.schools_manage_class_exam(p_school_id uuid,p_branch_id uuid,p_action text,p_input jsonb)
returns uuid language sql security invoker set search_path='' as $$
 select schools_private.manage_class_exam(p_school_id,p_branch_id,p_action,p_input)
$$;
revoke all on function public.schools_manage_class_exam(uuid,uuid,text,jsonb) from public,anon,authenticated;
grant execute on function public.schools_manage_class_exam(uuid,uuid,text,jsonb) to authenticated;

-- Keep the same guarantees for the older table endpoints. Legacy single-subject exams are unaffected.
create function schools_private.guard_grouped_exam_paper()
returns trigger language plpgsql set search_path='' as $$
begin
 if tg_op='UPDATE' and (old.group_id is distinct from new.group_id or (old.group_id is not null and
  (old.class_id,old.subject_id,old.name) is distinct from (new.class_id,new.subject_id,new.name))) then
  raise exception 'Cannot change the identity of an exam paper' using errcode='22023';end if;
 if tg_op='INSERT' and new.group_id is not null and (
  not exists(select from public.school_exam_groups g where g.school_id=new.school_id and g.class_id=new.class_id and g.id=new.group_id and g.name=new.name)
  or not exists(select from public.school_class_subjects j where j.school_id=new.school_id and j.class_id=new.class_id and j.subject_id=new.subject_id)
 ) then raise exception 'Choose a subject assigned to this exam’s class' using errcode='22023';end if;
 if new.group_id is not null and new.published and (tg_op='INSERT' or not old.published) and
  not exists(select from public.school_exam_results r where r.school_id=new.school_id and r.exam_id=new.id) then
  raise exception 'Record marks before publishing this subject’s results' using errcode='22023';end if;
 if tg_op='UPDATE' and old.group_id is not null and old.published and not new.published then
  raise exception 'Cannot unpublish this subject’s results' using errcode='55000';end if;
 return new;
end $$;
revoke all on function schools_private.guard_grouped_exam_paper() from public,anon,authenticated;
create trigger check_grouped_exam_paper before insert or update on public.school_exams
 for each row execute function schools_private.guard_grouped_exam_paper();
create function schools_private.guard_grouped_exam_marks()
returns trigger language plpgsql set search_path='' as $$
declare locked boolean;
begin
 if tg_op='UPDATE' and (old.exam_id,old.student_id,old.class_id) is distinct from (new.exam_id,new.student_id,new.class_id) then
  raise exception 'Cannot move an exam mark to a different paper, class or student' using errcode='22023';end if;
 select e.published into locked from public.school_exams e
 where e.school_id=new.school_id and e.id=new.exam_id and e.group_id is not null for update;
 if locked is true then
  raise exception 'This subject’s results are already published' using errcode='55000';end if;
 return new;
end $$;
revoke all on function schools_private.guard_grouped_exam_marks() from public,anon,authenticated;
create trigger check_grouped_exam_marks before insert or update on public.school_exam_results
 for each row execute function schools_private.guard_grouped_exam_marks();
commit;
