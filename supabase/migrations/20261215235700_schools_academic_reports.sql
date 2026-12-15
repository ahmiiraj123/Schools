begin;
create table public.school_academic_documents(
 school_id uuid not null, student_id uuid not null, id uuid not null default gen_random_uuid(),
 kind text not null check(kind in ('report_card','achievement_certificate')),
 term_label text not null, start_day date not null, end_day date not null,
 document jsonb not null, approved_by uuid not null references auth.users(id), approved_at timestamptz not null default now(),
 primary key(school_id,id), foreign key(school_id,student_id) references public.school_students(school_id,id),
 unique(school_id,student_id,kind,start_day,end_day), check(end_day>=start_day and end_day-start_day<=366)
);
alter table public.school_academic_documents enable row level security;
revoke all on public.school_academic_documents from public,anon,authenticated;
grant select(school_id,student_id,id,kind,term_label,start_day,end_day,document,approved_at) on public.school_academic_documents to authenticated;
create policy read_academic_documents on public.school_academic_documents for select to authenticated using(schools_private.can_read_student(school_id,student_id));
create function schools_private.issue_academic_document(t uuid,s uuid,k text,label text,day_from date,day_to date,achievement text)
returns uuid language plpgsql security definer set search_path='' as $$
declare person text; school text; published jsonb; doc uuid; actor uuid:=auth.uid();
begin
 if actor is null or not schools_private.has_role(t,array['owner','principal','vice_principal','administrator']::public.school_role[]) then raise exception 'Permission denied' using errcode='42501'; end if;
 if nullif(trim(label),'') is null or length(label)>80 or day_from is null or day_to is null or day_to<day_from or day_to-day_from>366
 then raise exception 'Valid term and date range required' using errcode='22023'; end if;
 select st.display_name,sh.name into strict person,school from public.school_students st join public.schools sh on sh.id=st.school_id where st.school_id=t and st.id=s;
 if k='report_card' then
  select jsonb_agg(jsonb_build_object('exam',e.name,'subject',sub.name,'score_percent',r.score_percent,'date',(e.scheduled_at at time zone 'UTC')::date) order by e.scheduled_at,e.id)
  into published from public.school_exam_results r join public.school_exams e on e.school_id=r.school_id and e.id=r.exam_id
  join public.school_subjects sub on sub.school_id=e.school_id and sub.id=e.subject_id
  where r.school_id=t and r.student_id=s and e.published and (e.scheduled_at at time zone 'UTC')::date between day_from and day_to;
  if published is null then raise exception 'No published marks in term' using errcode='22023'; end if;
 elsif k='achievement_certificate' then
  if nullif(trim(achievement),'') is null or length(achievement)>160 then raise exception 'Achievement text required' using errcode='22023'; end if;
 else raise exception 'Unsupported kind' using errcode='22023';
 end if;
 insert into public.school_academic_documents(school_id,student_id,kind,term_label,start_day,end_day,document,approved_by)
 values(t,s,k,trim(label),day_from,day_to,jsonb_strip_nulls(jsonb_build_object('student_name',person,'school_name',school,'marks',published,'achievement',case when k='achievement_certificate' then trim(achievement) end)),actor)
 returning id into doc;
 return doc;
end $$;
revoke all on function schools_private.issue_academic_document(uuid,uuid,text,text,date,date,text) from public,anon,authenticated;
grant execute on function schools_private.issue_academic_document(uuid,uuid,text,text,date,date,text) to authenticated;
create function public.schools_issue_academic_document(p_school_id uuid,p_student_id uuid,p_kind text,p_term_label text,p_start_day date,p_end_day date,p_achievement text default null)
returns uuid language sql security invoker set search_path='' as $$ select schools_private.issue_academic_document($1,$2,$3,$4,$5,$6,$7) $$;
revoke all on function public.schools_issue_academic_document(uuid,uuid,text,text,date,date,text) from public,anon,authenticated;
grant execute on function public.schools_issue_academic_document(uuid,uuid,text,text,date,date,text) to authenticated;
create function public.schools_academic_summary(p_school_id uuid,p_start_day date,p_end_day date) returns jsonb language plpgsql stable security invoker set search_path='' as $$
declare attendance jsonb; marks jsonb;
begin
 if not schools_private.has_role(p_school_id,array['owner','principal','vice_principal','administrator']::public.school_role[]) then raise exception 'Permission denied' using errcode='42501'; end if;
 if p_start_day is null or p_end_day is null or p_end_day<p_start_day or p_end_day-p_start_day>366 then raise exception 'Valid date range required' using errcode='22023'; end if;
 select jsonb_build_object('recorded',count(*),'present',count(*) filter(where status='present'),'absent',count(*) filter(where status='absent'),'late',count(*) filter(where status='late'),'excused',count(*) filter(where status='excused')) into attendance
 from public.school_attendance where school_id=p_school_id and day between p_start_day and p_end_day;
 select jsonb_build_object('published_marks',count(*),'average_score',round(avg(r.score_percent),2)) into marks
 from public.school_exam_results r join public.school_exams e on e.school_id=r.school_id and e.id=r.exam_id
 where r.school_id=p_school_id and e.published and (e.scheduled_at at time zone 'UTC')::date between p_start_day and p_end_day;
 return jsonb_build_object('attendance',attendance,'exams',marks);
end $$;
revoke all on function public.schools_academic_summary(uuid,date,date) from public,anon,authenticated;
grant execute on function public.schools_academic_summary(uuid,date,date) to authenticated;
commit;
