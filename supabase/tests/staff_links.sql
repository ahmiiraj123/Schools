\set ON_ERROR_STOP on
begin;
insert into auth.users(id) values ('00000000-0000-0000-0000-000000000011'),('00000000-0000-0000-0000-000000000012'),('00000000-0000-0000-0000-000000000013'),('00000000-0000-0000-0000-000000000014'),('00000000-0000-0000-0000-000000000015');
insert into schools_private.platform_operators values ('00000000-0000-0000-0000-000000000011');
set local role anon;
do $$ begin
 begin perform public.schools_create_school('Test','test','00000000-0000-0000-0000-000000000012','Main'); raise exception 'Unexpectedly authorized'; exception when insufficient_privilege then null; end;
end $$;
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000011',true),set_config('request.jwt.claims','{"aal":"aal1"}',true);
do $$ begin
 begin perform public.schools_create_school('Test','test','00000000-0000-0000-0000-000000000012','Main'); raise exception 'Unexpectedly authorized'; exception when insufficient_privilege then null; end;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000011',true),set_config('request.jwt.claims','{"aal":"aal2"}',true);
select public.schools_create_school('Test','school-write-test','00000000-0000-0000-0000-000000000012','Main') as tenant \gset
select public.schools_create_school('Other Test','other-school-write-test','00000000-0000-0000-0000-000000000012','Main') as other \gset
select public.schools_set_status(:'tenant','active');
select public.schools_set_status(:'other','active');
do $$ begin
 if (select count(*) from public.schools_platform_schools()) <> 2 then raise exception 'platform listing failed'; end if;
 if (select count(*) from public.schools) <> 0 then raise exception 'operator should not have automatic tenant record access'; end if;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000012',true),set_config('request.jwt.claims','{"aal":"aal1"}',true);
select id as branch from public.school_branches where school_id=:'tenant' \gset
select id as other_branch from public.school_branches where school_id=:'other' \gset
select public.schools_save_class(:'tenant',:'branch','Class A','2099') as class \gset
select public.schools_save_class(:'tenant',:'branch','Class B','2099') as class_b \gset
select public.schools_upsert_membership(:'tenant','00000000-0000-0000-0000-000000000013','teacher',true);
select public.schools_upsert_membership(:'tenant','00000000-0000-0000-0000-000000000014','receptionist',true);
select public.schools_upsert_membership(:'tenant','00000000-0000-0000-0000-000000000015','parent',true);
select set_config('test.tenant',:'tenant',true),set_config('test.other',:'other',true),set_config('test.branch',:'branch',true),set_config('test.class',:'class',true);
do $$ begin
 begin perform public.schools_upsert_membership(current_setting('test.tenant')::uuid,'00000000-0000-0000-0000-000000000013','owner',true); raise exception 'Unexpectedly authorized'; exception when insufficient_privilege then null; end;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000014',true),set_config('request.jwt.claims','{"aal":"aal1"}',true);
select public.schools_save_admission(:'tenant',:'branch','Synthetic applicant','applied') as adm \gset
select set_config('test.adm',:'adm',true);
do $$ begin
 begin perform public.schools_save_admission(current_setting('test.tenant')::uuid,current_setting('test.branch')::uuid,'Synthetic applicant','approved',current_setting('test.adm')::uuid); raise exception 'Unexpectedly authorized'; exception when insufficient_privilege then null; end;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000012',true),set_config('request.jwt.claims','{"aal":"aal1"}',true);
select public.schools_save_admission(:'tenant',:'branch','Synthetic applicant','approved',:'adm');
select public.schools_enroll_student(:'tenant',:'class','QA-1','Synthetic student',:'adm') as student \gset
select public.schools_enroll_student(:'tenant',:'class_b','QA-2','Other synthetic student') as student_b \gset
select set_config('test.student',:'student',true),set_config('test.student_b',:'student_b',true);
select public.schools_set_teacher_assignment(:'tenant',:'class','00000000-0000-0000-0000-000000000013',true);
select public.schools_set_guardian_link(:'tenant',:'student','00000000-0000-0000-0000-000000000015',true);
select public.schools_upsert_membership(:'tenant','00000000-0000-0000-0000-000000000014','student',true);
select public.schools_set_student_account(:'tenant',:'student','00000000-0000-0000-0000-000000000014',true);
do $$ begin
 begin perform public.schools_set_teacher_assignment(current_setting('test.other')::uuid,current_setting('test.class')::uuid,'00000000-0000-0000-0000-000000000013',true);
 raise exception 'Unexpectedly authorized cross-school assignment'; exception when insufficient_privilege then null; end;
 begin perform public.schools_set_guardian_link(current_setting('test.tenant')::uuid,current_setting('test.student')::uuid,'00000000-0000-0000-0000-000000000013',true);
 raise exception 'Unexpectedly authorized non-parent link'; exception when insufficient_privilege then null; end;
 if (select count(*) from public.schools_class_teacher_links(current_setting('test.tenant')::uuid,current_setting('test.class')::uuid)) <> 1 then raise exception 'teacher list failed'; end if;
 if (select count(*) from public.schools_student_guardian_links(current_setting('test.tenant')::uuid,current_setting('test.student')::uuid)) <> 1 then raise exception 'guardian list failed'; end if;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000015',true);
do $$ begin
 if (select count(*) from public.school_students) <> 1 then raise exception 'guardian scope violated'; end if;
 begin perform public.schools_student_guardian_links(current_setting('test.tenant')::uuid,current_setting('test.student')::uuid);
 raise exception 'Unexpectedly authorized guardian list'; exception when insufficient_privilege then null; end;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000014',true);
do $$ begin
 if (select count(*) from public.school_students) <> 1 then raise exception 'student scope violated'; end if;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000013',true),set_config('request.jwt.claims','{"aal":"aal1"}',true);
select public.schools_set_attendance(:'tenant',:'student','2099-01-03','present');
do $$ begin
 begin perform public.schools_set_attendance(current_setting('test.tenant')::uuid,current_setting('test.student_b')::uuid,'2099-01-03','present'); raise exception 'Unexpectedly authorized'; exception when insufficient_privilege then null; end;
end $$;
do $$ begin
 begin perform public.schools_upsert_membership(current_setting('test.tenant')::uuid,'00000000-0000-0000-0000-000000000013','administrator',true); raise exception 'Unexpectedly authorized'; exception when insufficient_privilege then null; end;
end $$;
do $$ begin
 begin perform public.schools_set_attendance(current_setting('test.other')::uuid,current_setting('test.student')::uuid,'2099-01-03','present'); raise exception 'Unexpectedly authorized'; exception when insufficient_privilege then null; end;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000015',true),set_config('request.jwt.claims','{"aal":"aal1"}',true);
do $$ begin
 begin perform public.schools_set_attendance(current_setting('test.tenant')::uuid,current_setting('test.student')::uuid,'2099-01-03','present'); raise exception 'Unexpectedly authorized'; exception when insufficient_privilege then null; end;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000011',true),set_config('request.jwt.claims','{"aal":"aal2"}',true);
select public.schools_set_status(:'tenant','suspended');
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000012',true),set_config('request.jwt.claims','{"aal":"aal1"}',true);
do $$ begin
 begin perform public.schools_save_class(current_setting('test.tenant')::uuid,current_setting('test.branch')::uuid,'Suspended school','2099'); raise exception 'Unexpectedly authorized'; exception when insufficient_privilege then null; end;
end $$;
reset role;
do $$ begin
 if (select count(*) from schools_private.audit_log where action='attendance.present') <> 1 then raise exception 'attendance audit violated'; end if;
 if (select count(*) from schools_private.audit_log where subject_user_id is not null) <> 3 then raise exception 'link audits missing'; end if;
 if (select count(*) from public.school_admissions where stage='enrolled') <> 1 then raise exception 'admission not enrolled'; end if;
end $$;
rollback;
