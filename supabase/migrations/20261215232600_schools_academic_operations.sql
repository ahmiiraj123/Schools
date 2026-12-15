begin;
create extension if not exists btree_gist with schema extensions;
set local search_path=public,extensions;
create function schools_private.academic_lead(uuid) returns boolean language sql stable security invoker set search_path='' as $$select schools_private.has_role($1,array['owner','principal','vice_principal','administrator','exam_officer']::public.school_role[])$$;
create function schools_private.academic_teacher(t uuid,c uuid) returns boolean language sql stable security definer set search_path='' as $$select schools_private.has_role(t,array['teacher']::public.school_role[]) and exists(select 1 from schools_private.teacher_classes tc where tc.school_id=t and tc.class_id=c and tc.teacher_user_id=(select auth.uid()))$$;
create function schools_private.academic_read_class(t uuid,c uuid) returns boolean language sql stable security definer set search_path='' as $$select schools_private.academic_lead(t) or schools_private.academic_teacher(t,c) or exists(select 1 from public.school_students st where st.school_id=t and st.class_id=c and schools_private.can_read_student(t,st.id))$$;
revoke execute on function schools_private.academic_lead(uuid),schools_private.academic_teacher(uuid,uuid),schools_private.academic_read_class(uuid,uuid) from public,anon;
grant execute on function schools_private.academic_lead(uuid),schools_private.academic_teacher(uuid,uuid),schools_private.academic_read_class(uuid,uuid) to authenticated;
create table public.school_subjects(
 school_id uuid not null references public.schools(id),id uuid not null default gen_random_uuid(), name text not null check(length(trim(name)) between 1 and 100),
 primary key (school_id,id), unique(school_id,name));
create table public.school_lessons(
 school_id uuid not null,class_id uuid not null,subject_id uuid not null,teacher_user_id uuid not null, id uuid not null default gen_random_uuid(),
 begins_at timestamptz not null,ends_at timestamptz not null,room text not null check(room=lower(trim(room)) and length(room) between 1 and 80),
 check(ends_at>begins_at and ends_at-begins_at<=interval '12 hours'), primary key(school_id,id),
 foreign key(school_id,class_id) references public.school_classes(school_id,id),
 foreign key(school_id,subject_id) references public.school_subjects(school_id,id),
 foreign key(school_id,teacher_user_id,class_id) references schools_private.teacher_classes(school_id,teacher_user_id,class_id),
 exclude using gist (school_id with =, teacher_user_id with =, tstzrange(begins_at,ends_at,'[)') with &&),
 exclude using gist (school_id with =, class_id with =, tstzrange(begins_at,ends_at,'[)') with &&),
 exclude using gist (school_id with =, room with =, tstzrange(begins_at,ends_at,'[)') with &&));
create table public.school_assignments(
 school_id uuid not null,class_id uuid not null,subject_id uuid not null,id uuid not null default gen_random_uuid(),
 title text not null check(length(trim(title)) between 1 and 120), instructions text not null check(length(instructions)<=6000),
 due_at timestamptz not null,published boolean not null default false, primary key(school_id,id),
 foreign key(school_id,class_id) references public.school_classes(school_id,id),
 foreign key(school_id,subject_id) references public.school_subjects(school_id,id));
create table public.school_exams(
 school_id uuid not null,class_id uuid not null,subject_id uuid not null,id uuid not null default gen_random_uuid(), name text not null check(length(trim(name)) between 1 and 100),
 scheduled_at timestamptz not null,published boolean not null default false, primary key(school_id,id), unique(school_id,class_id,id),
 foreign key(school_id,class_id) references public.school_classes(school_id,id),
 foreign key(school_id,subject_id) references public.school_subjects(school_id,id));
alter table public.school_students add constraint school_students_class_identity unique(school_id,class_id,id);
create table public.school_exam_results(
 school_id uuid not null,class_id uuid not null,exam_id uuid not null,student_id uuid not null,
 score_percent numeric(5,2) not null check(score_percent between 0 and 100), primary key(school_id,exam_id,student_id),
 foreign key(school_id,class_id,exam_id) references public.school_exams(school_id,class_id,id),
 foreign key(school_id,class_id,student_id) references public.school_students(school_id,class_id,id));
create index school_exam_results_student on public.school_exam_results(school_id,student_id);
alter table public.school_subjects enable row level security;
revoke all on table public.school_subjects from anon,authenticated,public;
grant select,insert,update on table public.school_subjects to authenticated;
create policy academic_read on public.school_subjects for select to authenticated using (schools_private.has_role(school_id));
create policy academic_add on public.school_subjects for insert to authenticated with check (schools_private.academic_lead(school_id));
create policy academic_edit on public.school_subjects for update to authenticated using (schools_private.academic_lead(school_id)) with check (schools_private.academic_lead(school_id));
alter table public.school_lessons enable row level security;
revoke all on table public.school_lessons from anon,authenticated,public;
grant select,insert,update on table public.school_lessons to authenticated;
create policy academic_read on public.school_lessons for select to authenticated using (schools_private.academic_read_class(school_id,class_id));
create policy academic_add on public.school_lessons for insert to authenticated with check (schools_private.academic_lead(school_id));
create policy academic_edit on public.school_lessons for update to authenticated using (schools_private.academic_lead(school_id)) with check (schools_private.academic_lead(school_id));
alter table public.school_assignments enable row level security;
revoke all on table public.school_assignments from anon,authenticated,public;
grant select,insert,update on table public.school_assignments to authenticated;
create policy academic_read on public.school_assignments for select to authenticated using ((schools_private.academic_lead(school_id) or schools_private.academic_teacher(school_id,class_id) or (published and schools_private.academic_read_class(school_id,class_id))));
create policy academic_add on public.school_assignments for insert to authenticated with check ((schools_private.academic_lead(school_id) or schools_private.academic_teacher(school_id,class_id)));
create policy academic_edit on public.school_assignments for update to authenticated using ((schools_private.academic_lead(school_id) or schools_private.academic_teacher(school_id,class_id))) with check ((schools_private.academic_lead(school_id) or schools_private.academic_teacher(school_id,class_id)));
alter table public.school_exams enable row level security;
revoke all on table public.school_exams from anon,authenticated,public;
grant select,insert,update on table public.school_exams to authenticated;
create policy academic_read on public.school_exams for select to authenticated using ((schools_private.academic_lead(school_id) or schools_private.academic_teacher(school_id,class_id) or (published and schools_private.academic_read_class(school_id,class_id))));
create policy academic_add on public.school_exams for insert to authenticated with check (schools_private.academic_lead(school_id));
create policy academic_edit on public.school_exams for update to authenticated using (schools_private.academic_lead(school_id)) with check (schools_private.academic_lead(school_id));
alter table public.school_exam_results enable row level security;
revoke all on table public.school_exam_results from anon,authenticated,public;
grant select,insert,update on table public.school_exam_results to authenticated;
create policy academic_read on public.school_exam_results for select to authenticated using ((schools_private.academic_lead(school_id) or schools_private.academic_teacher(school_id,class_id) or (schools_private.can_read_student(school_id,student_id) and exists(select 1 from public.school_exams e where e.school_id=school_exam_results.school_id and e.id=school_exam_results.exam_id and e.published))));
create policy academic_add on public.school_exam_results for insert to authenticated with check (schools_private.academic_lead(school_id));
create policy academic_edit on public.school_exam_results for update to authenticated using (schools_private.academic_lead(school_id)) with check (schools_private.academic_lead(school_id));
commit;
