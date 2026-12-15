\set ON_ERROR_STOP on
begin;
insert into auth.users values ('00000000-0000-0000-0000-000000000020'),('00000000-0000-0000-0000-000000000021'),('00000000-0000-0000-0000-000000000023');
insert into public.schools(id,name,slug,status) values ('00000000-0000-0000-0000-000000000001','Synthetic','synthetic','active');
insert into public.school_memberships values ('00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000020','owner',true),('00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000021','teacher',true),('00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000023','parent',true);
insert into public.school_branches values ('00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000004','Demo');
insert into public.school_classes values ('00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000003','00000000-0000-0000-0000-000000000004','101','2099');
insert into schools_private.teacher_classes values ('00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000003','00000000-0000-0000-0000-000000000021');
insert into public.school_students(school_id,id,class_id,student_number,display_name) values ('00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000022','00000000-0000-0000-0000-000000000003','S1','Synthetic');
insert into schools_private.guardians values ('00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000022','00000000-0000-0000-0000-000000000023',now());
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000020',true);
insert into public.school_subjects values ('00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000004','Math');
insert into public.school_exams(school_id,class_id,subject_id,id,name,scheduled_at) values ('00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000003','00000000-0000-0000-0000-000000000004','00000000-0000-0000-0000-000000000005','Mock exam','2099-01-01');
insert into public.school_exam_results values ('00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000003','00000000-0000-0000-0000-000000000005','00000000-0000-0000-0000-000000000022',91);
insert into public.school_lessons(school_id,class_id,subject_id,teacher_user_id,begins_at,ends_at,room) values ('00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000003','00000000-0000-0000-0000-000000000004','00000000-0000-0000-0000-000000000021','2099-01-01 09:00Z','2099-01-01 10:00Z','a');
do $$ begin
 begin
 insert into public.school_lessons(school_id,class_id,subject_id,teacher_user_id,begins_at,ends_at,room) values ('00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000003','00000000-0000-0000-0000-000000000004','00000000-0000-0000-0000-000000000021','2099-01-01 09:30Z','2099-01-01 10:30Z','a');
 raise exception 'clash allowed';
 exception when exclusion_violation then null; end;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000023',true);
do $$ begin if exists(select from public.school_exam_results) then raise exception 'draft result leaked'; end if; end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000021',true);
insert into public.school_assignments values ('00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000003','00000000-0000-0000-0000-000000000004','00000000-0000-0000-0000-000000000006','Practice','Read pages',now(),true);
do $$ begin
 update public.school_exam_results set score_percent=100;
 if found then raise exception 'teacher updated marks'; end if;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000020',true);
update public.school_exams set published=true;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000023',true);
do $$ begin
 if (select count(*) from public.school_exam_results where score_percent=91) <> 1 or (select count(*) from public.school_assignments) <> 1 then raise exception 'published content not visible'; end if;
end $$;
set local role anon;
do $$ begin if has_table_privilege(current_user,'public.school_exam_results','SELECT') then raise exception 'anonymous table access'; end if; end $$;
rollback;
