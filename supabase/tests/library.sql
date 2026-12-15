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

set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000011',true);
do $$
declare a uuid := '00000000-0000-0000-0000-000000000001'; b uuid := '00000000-0000-0000-0000-000000000002'; s uuid := '00000000-0000-0000-0000-000000000003'; t uuid; c uuid; l uuid;
begin
 t:=public.schools_library_add_title(a,'Fictional catalogue item','Synthetic author',null);
 c:=public.schools_library_add_copy(a,t,'SIM-1');
 begin perform public.schools_library_add_title(b,'Cross-tenant',null,null); raise exception 'Cross-tenant write unexpectedly permitted'; exception when insufficient_privilege then null; end;
 begin perform public.schools_library_checkout(a,c,'00000000-0000-0000-0000-000000000005',current_date+2); raise exception 'Invalid borrower accepted'; exception when foreign_key_violation then null; end;
 if (select status from public.school_library_copies where id=c)<>'available' then raise exception 'Failed checkout changed stock'; end if;
 l:=public.schools_library_checkout(a,c,s,current_date+2);
 begin perform public.schools_library_checkout(a,c,s,current_date+2); raise exception 'Duplicate checkout succeeded'; exception when invalid_parameter_value then null; end;
 if (select status from public.school_library_copies where id=c)<>'checked_out' then raise exception 'Stock did not change'; end if;
 perform public.schools_library_return(a,l);
 if (select status from public.school_library_copies where id=c)<>'available' then raise exception 'Return did not restore stock'; end if;
 begin perform public.schools_library_return(a,l); raise exception 'Duplicate return succeeded'; exception when invalid_parameter_value then null; end;
end;
$$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000012',true);
do $$ begin
 if (select count(*) from public.school_library_loans)<>0 then raise exception 'Teacher sees loans'; end if;
 if (select count(*) from public.school_library_titles)<>1 then raise exception 'Teacher cannot browse catalogue'; end if;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000013',true);
do $$ begin if (select count(*) from public.school_library_loans)<>1 then raise exception 'Verified guardian cannot see loan'; end if; end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000014',true);
do $$ begin if (select count(*) from public.school_library_loans)<>1 then raise exception 'Student cannot see own loan'; end if; end $$;
set local role anon;
do $$ begin if has_table_privilege(current_user,'public.school_library_titles','select') then raise exception 'Anonymous can browse catalogue'; end if; end $$;
rollback;
