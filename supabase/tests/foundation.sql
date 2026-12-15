\set ON_ERROR_STOP on
begin;
insert into auth.users(id) values ('00000000-0000-0000-0000-000000000011'),('00000000-0000-0000-0000-000000000012'),('00000000-0000-0000-0000-000000000013'),('00000000-0000-0000-0000-000000000014'),('00000000-0000-0000-0000-000000000015');
insert into public.schools(id,name,slug,status) values ('00000000-0000-0000-0000-000000000001','Synthetic A','synthetic-a','active'), ('00000000-0000-0000-0000-000000000002','Synthetic B','synthetic-b','active');
insert into public.school_branches(school_id,id,name) values ('00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000003','Demo'),('00000000-0000-0000-0000-000000000002','00000000-0000-0000-0000-000000000003','Demo');
insert into public.school_classes(school_id,id,branch_id,name,academic_year) values ('00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000003','00000000-0000-0000-0000-000000000003','Test A','2099'),('00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000004','00000000-0000-0000-0000-000000000003','Test B','2099'),('00000000-0000-0000-0000-000000000002','00000000-0000-0000-0000-000000000003','00000000-0000-0000-0000-000000000003','Test C','2099');
insert into public.school_students(school_id,id,class_id,user_id,student_number,display_name) values ('00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000003','00000000-0000-0000-0000-000000000003','00000000-0000-0000-0000-000000000014','1','Synthetic 1'),('00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000004','00000000-0000-0000-0000-000000000004',null,'2','Synthetic 2'),('00000000-0000-0000-0000-000000000002','00000000-0000-0000-0000-000000000003','00000000-0000-0000-0000-000000000003',null,'1','Synthetic 3');
insert into public.school_memberships values ('00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000011','owner',true),('00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000012','teacher',true),('00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000013','parent',true),('00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000014','student',true),('00000000-0000-0000-0000-000000000002','00000000-0000-0000-0000-000000000015','owner',false);
insert into schools_private.teacher_classes values ('00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000003','00000000-0000-0000-0000-000000000012');
insert into schools_private.guardians values ('00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000003','00000000-0000-0000-0000-000000000013',now());
insert into public.school_admissions(school_id,branch_id,applicant_name) values ('00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000003','Demo'),('00000000-0000-0000-0000-000000000002','00000000-0000-0000-0000-000000000003','Demo');
insert into public.school_attendance values ('00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000003','2099-01-01','present'),('00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000004','2099-01-01','present'),('00000000-0000-0000-0000-000000000002','00000000-0000-0000-0000-000000000003','2099-01-01','present');
set local role anon;
do $$ begin
 if public.schools_readiness()->>'schema_version' <> '1' or has_table_privilege(current_user,'public.school_students','SELECT') then raise exception 'anon grant failed'; end if;
end $$;
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000011',true);
do $$ begin
 if (select count(*) from public.schools) <> 1 or (select count(*) from public.school_students) <> 2 or (select count(*) from public.school_admissions) <> 1 then raise exception 'incorrect role visibility'; end if;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000012',true);
do $$ begin
 if (select count(*) from public.schools) <> 1 or (select count(*) from public.school_students) <> 1 or (select count(*) from public.school_admissions) <> 0 then raise exception 'incorrect role visibility'; end if;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000013',true);
do $$ begin
 if (select count(*) from public.schools) <> 1 or (select count(*) from public.school_students) <> 1 or (select count(*) from public.school_admissions) <> 0 then raise exception 'incorrect role visibility'; end if;
end $$;
do $$ begin
 if (select count(*) from public.school_attendance) <> 1 or has_table_privilege(current_user,'public.school_students','INSERT') then raise exception 'parent boundary failed'; end if;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000014',true);
do $$ begin
 if (select count(*) from public.schools) <> 1 or (select count(*) from public.school_students) <> 1 or (select count(*) from public.school_admissions) <> 0 then raise exception 'incorrect role visibility'; end if;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000015',true);
do $$ begin
 if (select count(*) from public.schools) <> 0 or (select count(*) from public.school_students) <> 0 or (select count(*) from public.school_admissions) <> 0 then raise exception 'incorrect role visibility'; end if;
end $$;
reset role;
update public.schools set status='suspended' where id='00000000-0000-0000-0000-000000000001';
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000011',true);
do $$ begin
 if (select count(*) from public.schools) <> 0 or (select count(*) from public.school_students) <> 0 or (select count(*) from public.school_admissions) <> 0 then raise exception 'incorrect role visibility'; end if;
end $$;
rollback;
