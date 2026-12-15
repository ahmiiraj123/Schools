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

insert into auth.users values ('00000000-0000-0000-0000-000000000024'),('00000000-0000-0000-0000-000000000025');
insert into public.school_memberships values ('00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000024','student',true),('00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000025','teacher',true);
update public.school_students set user_id='00000000-0000-0000-0000-000000000024' where id='00000000-0000-0000-0000-000000000022';
insert into public.school_subjects values ('00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000004','Math');
insert into public.school_assignments values
 ('00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000003','00000000-0000-0000-0000-000000000004','00000000-0000-0000-0000-000000000006','Live','Do work',now()+interval '1 day',true),
 ('00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000003','00000000-0000-0000-0000-000000000004','00000000-0000-0000-0000-000000000007','Late','Do work',now()-interval '1 day',true),
 ('00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000003','00000000-0000-0000-0000-000000000004','00000000-0000-0000-0000-000000000008','Draft','Do work',now()+interval '1 day',false);
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000024',true);
insert into public.school_assignment_submissions(school_id,class_id,assignment_id,student_id,response) values ('00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000003','00000000-0000-0000-0000-000000000006','00000000-0000-0000-0000-000000000022','Answer');
do $$ declare target uuid; begin
 foreach target in array array['00000000-0000-0000-0000-000000000007'::uuid,'00000000-0000-0000-0000-000000000008'::uuid] loop
 begin
 insert into public.school_assignment_submissions(school_id,class_id,assignment_id,student_id,response) values ('00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000003',target,'00000000-0000-0000-0000-000000000022','Forbidden');
 raise exception 'accepted expired or draft assignment';
 exception when insufficient_privilege then null; end;
 end loop;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000025',true);
do $$ begin
 if exists(select from public.school_assignment_submissions) then raise exception 'unassigned teacher read submission'; end if;
 begin
 insert into public.school_assignment_feedback(school_id,class_id,assignment_id,student_id,feedback) values ('00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000003','00000000-0000-0000-0000-000000000006','00000000-0000-0000-0000-000000000022','Denied');
 raise exception 'unassigned feedback saved';
 exception when insufficient_privilege then null; end;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000021',true);
insert into public.school_assignment_feedback(school_id,class_id,assignment_id,student_id,feedback) values ('00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000003','00000000-0000-0000-0000-000000000006','00000000-0000-0000-0000-000000000022','Good work');
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000023',true);
do $$ begin
 if (select count(*) from public.school_assignment_submissions)<>1 or (select count(*) from public.school_assignment_feedback)<>1 then raise exception 'verified guardian access missing'; end if;
end $$;
reset role;
do $$ begin if (select count(*) from schools_private.assignment_audit)<>2 then raise exception 'audit missing'; end if; end $$;
rollback;
