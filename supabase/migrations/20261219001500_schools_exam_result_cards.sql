-- Verifiable copies of a student's own published exam results.
-- The QR bearer token and complete result data are never stored in this table.
create table schools_private.exam_result_card_issues (
 token_hash bytea primary key check (octet_length(token_hash)=32),
 reference uuid not null unique default gen_random_uuid(),
 school_id uuid not null,
 student_id uuid not null,
 exam_id uuid not null,
 legacy boolean not null,
 snapshot_hash bytea not null check (octet_length(snapshot_hash)=32),
 issued_at timestamptz not null default clock_timestamp(),
 foreign key (school_id,student_id) references public.school_students(school_id,id) on delete cascade
);
alter table schools_private.exam_result_card_issues enable row level security;
revoke all on table schools_private.exam_result_card_issues from public, anon, authenticated, service_role;
create index exam_result_card_issues_rate
 on schools_private.exam_result_card_issues(school_id,student_id,issued_at desc);

-- Used solely from the RPCs below. Bind the verified copy to the full current
-- set of the student's published papers for this group, including revisions.
create function schools_private.exam_result_card_snapshot(
 p_school_id uuid,p_student_id uuid,p_exam_id uuid,p_legacy boolean
)
returns table(school_name text,exam_name text,student_name text,subjects jsonb,snapshot_hash bytea)
language sql stable set search_path='' as $$
 with identity_row as (
  select s.name school_name,st.display_name,st.student_number
  from public.school_students st
  join public.schools s on s.id=st.school_id and s.status='active'
  where st.school_id=p_school_id and st.id=p_student_id
   and exists(select 1 from public.school_memberships m where m.school_id=st.school_id
    and m.user_id=st.user_id and m.role='student' and m.active)
 ), papers as (
  select coalesce(g.name,e.name) exam_name,e.id,e.class_id,c.name class_name,
   coalesce(subj.name,'Subject') subject_name,e.subject_id,e.scheduled_at,e.results_published_at,
   e.xmin::text publication_revision,r.xmin::text result_revision,r.score_percent,g.passing_percentage
  from public.school_exam_results r
  join public.school_exams e on e.school_id=r.school_id and e.id=r.exam_id and e.class_id=r.class_id
  left join public.school_exam_groups g on g.school_id=e.school_id and g.id=e.group_id
  left join public.school_classes c on c.school_id=e.school_id and c.id=e.class_id
  left join public.school_subjects subj on subj.school_id=e.school_id and subj.id=e.subject_id
  where r.school_id=p_school_id and r.student_id=p_student_id and e.published
   and ((p_legacy and e.id=p_exam_id and e.group_id is null)
    or (not p_legacy and g.id=p_exam_id))
 ), result_set as (
  select min(p.exam_name) exam_name,jsonb_agg(jsonb_build_array(
   p.id,p.class_id,p.class_name,p.subject_id,p.subject_name,extract(epoch from p.scheduled_at),
   extract(epoch from p.results_published_at),p.publication_revision,p.result_revision,
   p.score_percent,p.passing_percentage
  ) order by p.id) details,jsonb_agg(jsonb_build_object('subject',p.subject_name,'score_percent',p.score_percent)
   order by p.scheduled_at,p.subject_name,p.id) subjects
  from papers p
  having count(*)>0
 )
 select i.school_name,x.exam_name,i.display_name,x.subjects,extensions.digest(jsonb_build_array(
  'v1',p_school_id,p_student_id,p_exam_id,p_legacy,i.school_name,i.display_name,i.student_number,x.exam_name,x.details
 )::text,'sha256')
 from identity_row i cross join result_set x
$$;
revoke all on function schools_private.exam_result_card_snapshot(uuid,uuid,uuid,boolean) from public, anon, authenticated, service_role;

create function public.schools_issue_exam_result_card(
 p_school_id uuid,p_exam_id uuid,p_legacy boolean default false
) returns jsonb
language plpgsql security definer set search_path='' as $$
declare
 pupil uuid; snapshot bytea; bearer text; card_reference uuid;
begin
 if p_school_id is null or p_exam_id is null or p_legacy is null
  or not coalesce(schools_private.has_role(p_school_id,array['student']::public.school_role[]),false) then
   raise exception 'Published result card is not available' using errcode='42501';
 end if;
 select st.id into pupil from public.school_students st
 where st.school_id=p_school_id and st.user_id=(select auth.uid());
 if pupil is null then
   raise exception 'Published result card is not available' using errcode='42501';
 end if;
 perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(
  'schools-exam-result-card:'||p_school_id::text||':'||pupil::text,0));
 select s.snapshot_hash into snapshot
 from schools_private.exam_result_card_snapshot(p_school_id,pupil,p_exam_id,p_legacy) s;
 if snapshot is null then
   raise exception 'Published result card is not available' using errcode='42501';
 end if;
 -- Only inspect a bounded set; serialization avoids parallel cap bypass.
 if (select count(*) from (select 1 from schools_private.exam_result_card_issues i
      where i.school_id=p_school_id and i.student_id=pupil and i.issued_at>=statement_timestamp()-interval '24 hours'
      limit 20) recent)>=20 then
   raise exception 'Daily result card limit reached. Try again tomorrow.' using errcode='54000';
 end if;
 bearer:=pg_catalog.encode(extensions.gen_random_bytes(32),'hex');
 insert into schools_private.exam_result_card_issues(token_hash,school_id,student_id,exam_id,legacy,snapshot_hash)
 values(extensions.digest(bearer,'sha256'),p_school_id,pupil,p_exam_id,p_legacy,snapshot)
 returning reference into card_reference;
 return jsonb_build_object('token',bearer,'reference',card_reference);
end;
$$;
revoke all on function public.schools_issue_exam_result_card(uuid,uuid,boolean) from public, anon, authenticated, service_role;
grant execute on function public.schools_issue_exam_result_card(uuid,uuid,boolean) to authenticated;

create function public.schools_verify_exam_result_card(p_token text) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare matched jsonb;
begin
 if p_token is null or length(p_token)<>64 or p_token!~'^[0-9a-f]{64}$' then
  return jsonb_build_object('verified',false);
 end if;
 select jsonb_build_object('verified',true,'school_name',s.school_name,'exam_name',s.exam_name,
  'issued_at',i.issued_at,'reference',i.reference) into matched
 from schools_private.exam_result_card_issues i
 cross join lateral schools_private.exam_result_card_snapshot(i.school_id,i.student_id,i.exam_id,i.legacy) s
 where i.token_hash=extensions.digest(p_token,'sha256') and i.snapshot_hash=s.snapshot_hash;
 return coalesce(matched,jsonb_build_object('verified',false));
end;
$$;
revoke all on function public.schools_verify_exam_result_card(text) from public, anon, authenticated, service_role;
grant execute on function public.schools_verify_exam_result_card(text) to anon,authenticated;

create function public.schools_resolve_my_exam_result_card(p_school_id uuid,p_token text) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare matched jsonb;
begin
 if p_token is null or length(p_token)<>64 or p_token!~'^[0-9a-f]{64}$'
  or not coalesce(schools_private.has_role(p_school_id,array['student']::public.school_role[]),false) then
  return null;
 end if;
 select jsonb_build_object('exam_id',i.exam_id,'legacy',i.legacy,'reference',i.reference,
  'school_name',s.school_name,'exam_name',s.exam_name,'student_name',s.student_name,'subjects',s.subjects) into matched
 from schools_private.exam_result_card_issues i
 join public.school_students st on st.school_id=i.school_id and st.id=i.student_id
 cross join lateral schools_private.exam_result_card_snapshot(i.school_id,i.student_id,i.exam_id,i.legacy) s
 where i.school_id=p_school_id and st.user_id=(select auth.uid()) and i.token_hash=extensions.digest(p_token,'sha256')
  and i.snapshot_hash=s.snapshot_hash;
 return matched;
end;
$$;
revoke all on function public.schools_resolve_my_exam_result_card(uuid,text) from public, anon, authenticated, service_role;
grant execute on function public.schools_resolve_my_exam_result_card(uuid,text) to authenticated;
