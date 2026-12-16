\set ON_ERROR_STOP on
begin;
insert into auth.users(id,email) values
('bc9e3e43-63cf-4d73-9c41-8a2a6a92b110','attendance-qa-owner@example.invalid'),
('bc9e3e43-63cf-4d73-9c41-8a2a6a92b111','attendance-qa-teacher-a@example.invalid'),
('bc9e3e43-63cf-4d73-9c41-8a2a6a92b112','attendance-qa-teacher-b@example.invalid'),
('bc9e3e43-63cf-4d73-9c41-8a2a6a92b113','attendance-pupil-login@example.invalid'),
('bc9e3e43-63cf-4d73-9c41-8a2a6a92b114','attendance-parent-login@example.invalid');
insert into public.schools(id,name,slug,status) values
('bc9e3e43-63cf-4d73-9c41-8a2a6a92b120','Pupil fixture A','pupil-fixture-a','active'),
('bc9e3e43-63cf-4d73-9c41-8a2a6a92b121','Pupil fixture B','pupil-fixture-b','active');
insert into public.school_branches(school_id,id,name) values
('bc9e3e43-63cf-4d73-9c41-8a2a6a92b120','bc9e3e43-63cf-4d73-9c41-8a2a6a92b130','Fixture branch A'),
('bc9e3e43-63cf-4d73-9c41-8a2a6a92b121','bc9e3e43-63cf-4d73-9c41-8a2a6a92b131','Fixture branch B');
insert into public.school_classes(school_id,id,branch_id,name,academic_year) values
('bc9e3e43-63cf-4d73-9c41-8a2a6a92b120','bc9e3e43-63cf-4d73-9c41-8a2a6a92b140','bc9e3e43-63cf-4d73-9c41-8a2a6a92b130','Fixture class A','2026/27'),
('bc9e3e43-63cf-4d73-9c41-8a2a6a92b121','bc9e3e43-63cf-4d73-9c41-8a2a6a92b141','bc9e3e43-63cf-4d73-9c41-8a2a6a92b131','Fixture class B','2026/27');
insert into public.school_memberships(school_id,user_id,role,active) values
('bc9e3e43-63cf-4d73-9c41-8a2a6a92b120','bc9e3e43-63cf-4d73-9c41-8a2a6a92b110','owner',true),
('bc9e3e43-63cf-4d73-9c41-8a2a6a92b120','bc9e3e43-63cf-4d73-9c41-8a2a6a92b111','teacher',true),
('bc9e3e43-63cf-4d73-9c41-8a2a6a92b120','bc9e3e43-63cf-4d73-9c41-8a2a6a92b112','teacher',true),
('bc9e3e43-63cf-4d73-9c41-8a2a6a92b120','bc9e3e43-63cf-4d73-9c41-8a2a6a92b113','student',true),
('bc9e3e43-63cf-4d73-9c41-8a2a6a92b120','bc9e3e43-63cf-4d73-9c41-8a2a6a92b114','parent',true);
insert into schools_private.teacher_classes(school_id,class_id,teacher_user_id) values
('bc9e3e43-63cf-4d73-9c41-8a2a6a92b120','bc9e3e43-63cf-4d73-9c41-8a2a6a92b140','bc9e3e43-63cf-4d73-9c41-8a2a6a92b111'),
('bc9e3e43-63cf-4d73-9c41-8a2a6a92b120','bc9e3e43-63cf-4d73-9c41-8a2a6a92b140','bc9e3e43-63cf-4d73-9c41-8a2a6a92b112');
insert into public.school_subjects(school_id,id,name) values
('bc9e3e43-63cf-4d73-9c41-8a2a6a92b120','bc9e3e43-63cf-4d73-9c41-8a2a6a92b170','Fixture maths'),
('bc9e3e43-63cf-4d73-9c41-8a2a6a92b120','bc9e3e43-63cf-4d73-9c41-8a2a6a92b171','Fixture history');
insert into public.school_lessons(school_id,id,class_id,subject_id,teacher_user_id,begins_at,ends_at,room) values
('bc9e3e43-63cf-4d73-9c41-8a2a6a92b120','bc9e3e43-63cf-4d73-9c41-8a2a6a92b180','bc9e3e43-63cf-4d73-9c41-8a2a6a92b140','bc9e3e43-63cf-4d73-9c41-8a2a6a92b170','bc9e3e43-63cf-4d73-9c41-8a2a6a92b111','2026-12-16 09:00+00','2026-12-16 10:00+00','fixture a'),
('bc9e3e43-63cf-4d73-9c41-8a2a6a92b120','bc9e3e43-63cf-4d73-9c41-8a2a6a92b181','bc9e3e43-63cf-4d73-9c41-8a2a6a92b140','bc9e3e43-63cf-4d73-9c41-8a2a6a92b171','bc9e3e43-63cf-4d73-9c41-8a2a6a92b112','2026-12-16 10:00+00','2026-12-16 11:00+00','fixture a');
insert into public.school_students(school_id,id,class_id,student_number,display_name) values
('bc9e3e43-63cf-4d73-9c41-8a2a6a92b120','bc9e3e43-63cf-4d73-9c41-8a2a6a92b190','bc9e3e43-63cf-4d73-9c41-8a2a6a92b140','FIX-A','Fixture pupil A'),
('bc9e3e43-63cf-4d73-9c41-8a2a6a92b121','bc9e3e43-63cf-4d73-9c41-8a2a6a92b191','bc9e3e43-63cf-4d73-9c41-8a2a6a92b141','FIX-B','Fixture pupil B');
update public.school_students set user_id='bc9e3e43-63cf-4d73-9c41-8a2a6a92b113' where school_id='bc9e3e43-63cf-4d73-9c41-8a2a6a92b120' and id='bc9e3e43-63cf-4d73-9c41-8a2a6a92b190';
insert into schools_private.guardians(school_id,student_id,guardian_user_id,verified_at) values ('bc9e3e43-63cf-4d73-9c41-8a2a6a92b120','bc9e3e43-63cf-4d73-9c41-8a2a6a92b190','bc9e3e43-63cf-4d73-9c41-8a2a6a92b114',now());
insert into schools_private.subscription_plans(id,name,status,billing_interval,currency,price_minor,features)
 values('bc9e3e43-63cf-4d73-9c41-8a2a6a92b150','Attendance fixture plan','active','monthly','GBP',0,array[]::text[]);
insert into public.school_plan_assignments(school_id,plan_id,plan_name,billing_interval,currency,price_minor,features,starts_on,ends_on,trial)
 select s,'bc9e3e43-63cf-4d73-9c41-8a2a6a92b150','Attendance fixture plan','monthly','GBP',0,array[]::text[],current_date-1,current_date+30,false
 from unnest(array['bc9e3e43-63cf-4d73-9c41-8a2a6a92b120'::uuid,'bc9e3e43-63cf-4d73-9c41-8a2a6a92b121'::uuid]) s;
set local role authenticated;
do $$
declare s uuid='bc9e3e43-63cf-4d73-9c41-8a2a6a92b120'; other_s uuid='bc9e3e43-63cf-4d73-9c41-8a2a6a92b121';
 c uuid='bc9e3e43-63cf-4d73-9c41-8a2a6a92b140'; subj1 uuid='bc9e3e43-63cf-4d73-9c41-8a2a6a92b170'; subj2 uuid='bc9e3e43-63cf-4d73-9c41-8a2a6a92b171';
 pupil uuid='bc9e3e43-63cf-4d73-9c41-8a2a6a92b190'; other_pupil uuid='bc9e3e43-63cf-4d73-9c41-8a2a6a92b191';
 l1 uuid='bc9e3e43-63cf-4d73-9c41-8a2a6a92b180'; l2 uuid='bc9e3e43-63cf-4d73-9c41-8a2a6a92b181'; d date='2026-12-16';
 teacher text='{"sub":"bc9e3e43-63cf-4d73-9c41-8a2a6a92b111","role":"authenticated","aal":"aal1"}';
 owner_jwt text='{"sub":"bc9e3e43-63cf-4d73-9c41-8a2a6a92b110","role":"authenticated","aal":"aal2"}';
begin
 perform set_config('request.jwt.claims',owner_jwt,true);
 perform public.schools_set_attendance(s,pupil,d,'present');
 if jsonb_array_length(public.schools_attendance_lessons(s,d))<>2 then raise exception 'School admin did not see both lessons'; end if;
 perform set_config('request.jwt.claims',teacher,true);
 if jsonb_array_length(public.schools_attendance_lessons(s,d,c,subj1))<>1 or jsonb_array_length(public.schools_attendance_lessons(s,d,c,subj2))<>0
  or jsonb_array_length(public.schools_attendance_lessons(s,d))<>1 then raise exception 'Class/subject filter leaked another teacher lesson'; end if;
 if jsonb_array_length(public.schools_lesson_attendance(s,l1))<>1 then raise exception 'Assigned lesson roster missing'; end if;
 if exists(select 1 from public.school_attendance where school_id=s and student_id=pupil) then raise exception 'Teacher saw daily data through legacy table'; end if;
 begin perform public.schools_set_attendance(s,pupil,d,'absent'); raise exception 'Teacher wrote whole-day attendance'; exception when insufficient_privilege then null; end;
 begin perform public.schools_lesson_attendance(s,l2); raise exception 'Teacher read other subject roster'; exception when insufficient_privilege then null; end;
 begin perform public.schools_mark_lesson_attendance(s,l2,pupil,'absent'); raise exception 'Teacher wrote other subject lesson'; exception when insufficient_privilege then null; end;
 begin perform public.schools_mark_lesson_attendance(s,l1,other_pupil,'absent'); raise exception 'Teacher wrote a pupil across schools'; exception when insufficient_privilege then null; end;
 begin perform public.schools_attendance_lessons(other_s,d); raise exception 'Teacher read across schools'; exception when insufficient_privilege then null; end;
 perform public.schools_mark_lesson_attendance(s,l1,pupil,'late');
 if (public.schools_lesson_attendance(s,l1)->0->>'status') is distinct from 'late' then raise exception 'Lesson mark not visible'; end if;
 perform set_config('request.jwt.claims',owner_jwt,true);
 if (select status from public.school_attendance where school_id=s and student_id=pupil and day=d) is distinct from 'present'
 or (public.schools_lesson_attendance(s,l2)->0->>'status') is not null then raise exception 'Period mark altered daily or other subject attendance'; end if;
 perform public.schools_mark_lesson_attendance(s,l2,pupil,'excused');
 begin update public.school_lessons set subject_id=subj2 where school_id=s and id=l1; raise exception 'Marked lesson subject could be rewritten'; exception when invalid_parameter_value then null; end;
 perform set_config('request.jwt.claims','{"sub":"bc9e3e43-63cf-4d73-9c41-8a2a6a92b113","role":"authenticated","aal":"aal1"}',true);
 if not exists(select 1 from public.school_attendance where school_id=s and student_id=pupil) then raise exception 'Pupil lost own daily data'; end if;
 begin perform public.schools_lesson_attendance(s,l1); raise exception 'Pupil read full class roster'; exception when insufficient_privilege then null; end;
 perform set_config('request.jwt.claims','{"sub":"bc9e3e43-63cf-4d73-9c41-8a2a6a92b114","role":"authenticated","aal":"aal1"}',true);
 if not exists(select 1 from public.school_attendance where school_id=s and student_id=pupil) then raise exception 'Guardian lost own pupil daily data'; end if;
 begin perform public.schools_lesson_attendance(s,l1); raise exception 'Guardian read full class roster'; exception when insufficient_privilege then null; end;
end $$;
reset role;
select 'lesson attendance scope passed' as result;
rollback;
