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

insert into public.school_attendance values ('00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000022','2099-01-01','present');
insert into public.school_subjects values ('00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000004','Math');
insert into public.school_exams(school_id,class_id,subject_id,id,name,scheduled_at) values ('00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000003','00000000-0000-0000-0000-000000000004','00000000-0000-0000-0000-000000000005','Mock exam','2099-01-01');
insert into public.school_exam_results values ('00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000003','00000000-0000-0000-0000-000000000005','00000000-0000-0000-0000-000000000022',91);
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000020',true);
do $$ begin
 begin perform public.schools_issue_academic_document('00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000022','report_card','Winter','2099-01-01','2099-02-01');raise exception 'draft result approved'; exception when invalid_parameter_value then null; end;
end $$;
update public.school_exams set published=true;
select public.schools_issue_academic_document('00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000022','report_card','Winter','2099-01-01','2099-02-01');
select public.schools_issue_academic_document('00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000022','achievement_certificate','Winter','2099-01-01','2099-02-01','Merit');
do $$ declare summary jsonb; begin
 select public.schools_academic_summary('00000000-0000-0000-0000-000000000001','2099-01-01','2099-02-01') into summary;
 if summary#>>'{attendance,present}' <> '1' or summary#>>'{exams,average_score}' <> '91.00' then raise exception 'bad totals'; end if;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000023',true);
do $$ begin
 if (select count(id) from public.school_academic_documents where document ? 'marks')<>1 then raise exception 'linked guardian could not read approved report'; end if;
 begin perform public.schools_academic_summary('00000000-0000-0000-0000-000000000001','2099-01-01','2099-02-01'); raise exception 'parent school aggregate allowed'; exception when insufficient_privilege then null; end;
end $$;
set local role anon;
do $$ begin
 if has_column_privilege(current_user,'public.school_academic_documents','document','SELECT') then raise exception 'anonymous access'; end if;
end $$;
rollback;
