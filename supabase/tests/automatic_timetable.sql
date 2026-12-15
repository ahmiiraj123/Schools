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

insert into public.school_subjects values ('00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000004','Math');
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000020',true);
insert into public.school_lessons(school_id,class_id,subject_id,teacher_user_id,begins_at,ends_at,room) values ('00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000003','00000000-0000-0000-0000-000000000004','00000000-0000-0000-0000-000000000021','2099-01-01 09:00Z','2099-01-01 10:00Z','a');
do $$
declare slots timestamptz[];
begin
 select array_agg(begins_at order by begins_at) into slots
 from public.schools_draft_timetable('00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000003','00000000-0000-0000-0000-000000000004','00000000-0000-0000-0000-000000000021','A','2099-01-01','2099-01-03',array[1,2,3,4,5,6,7],'09:00','12:00',60,2);
 if slots is distinct from array['2099-01-01 10:00Z'::timestamptz,'2099-01-02 09:00Z'::timestamptz] then raise exception 'wrong accepted draft'; end if;
 if (select count(*) from public.school_lessons)<>1 then raise exception 'draft wrote lessons'; end if;
 insert into public.school_lessons(school_id,class_id,subject_id,teacher_user_id,begins_at,ends_at,room) values ('00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000003','00000000-0000-0000-0000-000000000004','00000000-0000-0000-0000-000000000021','2099-01-02 09:00Z','2099-01-02 10:00Z','a');
 begin
 perform public.schools_save_timetable_batch('00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000003','00000000-0000-0000-0000-000000000004','00000000-0000-0000-0000-000000000021','a',60,slots);
 raise exception 'stale slots saved'; exception when exclusion_violation then null; end;
 if (select count(*) from public.school_lessons)<>2 then raise exception 'batch wrote partial lessons'; end if;
 select array_agg(begins_at order by begins_at) into slots
 from public.schools_draft_timetable('00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000003','00000000-0000-0000-0000-000000000004','00000000-0000-0000-0000-000000000021','A','2099-01-01','2099-01-03',array[1,2,3,4,5,6,7],'09:00','12:00',60,2);
 if public.schools_save_timetable_batch('00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000003','00000000-0000-0000-0000-000000000004','00000000-0000-0000-0000-000000000021','a',60,slots)<>2 then raise exception 'batch did not save'; end if;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000023',true);
do $$ begin
 begin perform public.schools_draft_timetable('00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000003','00000000-0000-0000-0000-000000000004','00000000-0000-0000-0000-000000000021','a','2099-01-01','2099-01-03',array[1],'09:00','12:00',60,1);
 raise exception 'guardian could draft'; exception when insufficient_privilege then null; end;
end $$;
rollback;
