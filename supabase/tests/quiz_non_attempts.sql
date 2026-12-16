begin;
insert into auth.users values ('00000000-0000-0000-0000-000000000020'),('00000000-0000-0000-0000-000000000021'),
 ('00000000-0000-0000-0000-000000000024'),('00000000-0000-0000-0000-000000000025'),('00000000-0000-0000-0000-000000000026');
insert into public.schools(id,name,slug,status) values ('00000000-0000-0000-0000-000000000001','Synthetic','synthetic','active');
insert into public.school_memberships(school_id,user_id,role,active) values
 ('00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000020','owner',true),
 ('00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000021','teacher',true),
 ('00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000024','student',true),
 ('00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000025','teacher',true),
 ('00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000026','student',true);
insert into public.school_branches(school_id,id,name) values ('00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000004','Fixture');
insert into public.school_classes(school_id,id,branch_id,name,academic_year) values
 ('00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000003','00000000-0000-0000-0000-000000000004','Grade 5','2099'),
 ('00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000009','00000000-0000-0000-0000-000000000004','Grade 6','2099');
insert into schools_private.teacher_classes(school_id,class_id,teacher_user_id) values
 ('00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000003','00000000-0000-0000-0000-000000000021'),
 ('00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000003','00000000-0000-0000-0000-000000000025');
insert into public.school_students(school_id,id,class_id,student_number,display_name,user_id) values
 ('00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000022','00000000-0000-0000-0000-000000000003','S1','Pupil','00000000-0000-0000-0000-000000000024'),
 ('00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000023','00000000-0000-0000-0000-000000000009','S2','Other','00000000-0000-0000-0000-000000000026');
insert into public.school_subjects(school_id,id,name) values
 ('00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000005','Maths'),
 ('00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000006','Science');
insert into public.school_class_subjects(school_id,class_id,subject_id) values
 ('00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000003','00000000-0000-0000-0000-000000000005'),
 ('00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000003','00000000-0000-0000-0000-000000000006');
insert into public.school_teacher_subjects(school_id,class_id,subject_id,teacher_user_id) values
 ('00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000003','00000000-0000-0000-0000-000000000005','00000000-0000-0000-0000-000000000021'),
 ('00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000003','00000000-0000-0000-0000-000000000006','00000000-0000-0000-0000-000000000025');

insert into auth.users values ('00000000-0000-0000-0000-000000000027'),('00000000-0000-0000-0000-000000000028'),
 ('00000000-0000-0000-0000-000000000029'),('00000000-0000-0000-0000-00000000002a');
insert into public.school_memberships(school_id,user_id,role,active) select '00000000-0000-0000-0000-000000000001',u.id,'student',true
 from auth.users u where u.id::text like '%0027' or u.id::text like '%0028' or u.id::text like '%0029' or u.id::text like '%002a';
insert into public.school_students(school_id,id,class_id,student_number,display_name,user_id)
 select '00000000-0000-0000-0000-000000000001',gen_random_uuid(),'00000000-0000-0000-0000-000000000003',
  'S-'||right(m.user_id::text,2),'Pupil '||right(m.user_id::text,2),m.user_id
 from public.school_memberships m where right(m.user_id::text,2) in ('27','28','29','2a');
-- Simulate a pre-migration publication (capture disabled only during this
-- disposable fixture transaction) to prove no retroactive failure.
alter table public.school_assignments disable trigger school_quiz_capture_eligibility;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000021',true);
set local role authenticated;
select public.schools_post_assignment('00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000003','00000000-0000-0000-0000-000000000005',
 'Pre-existing quiz','',now()+interval '1 hour',null,null,'quiz','[{"prompt":"Two plus two?","options":["Three","Four"],"correct_option":1}]');
reset role;
alter table public.school_assignments enable trigger school_quiz_capture_eligibility;
set local role authenticated;
do $$
declare t uuid:='00000000-0000-0000-0000-000000000001'; c uuid:='00000000-0000-0000-0000-000000000003';
 subject uuid:='00000000-0000-0000-0000-000000000005'; deadline timestamptz:=now()+interval '1 day';
 q jsonb:='[{"prompt":"Two plus two?","options":["Three","Four"],"correct_option":1}]';
 timed uuid; untimed uuid; queued uuid; v jsonb;
begin
 begin perform public.schools_post_quiz_with_rules(t,c,subject,'Invalid marks','',deadline,q,2);
  raise exception 'Out-of-range passing marks accepted';exception when invalid_parameter_value then null;end;
 timed:=(public.schools_post_quiz_with_rules(t,c,subject,'Future timed','',deadline,q,1,15)->>'id')::uuid;
 untimed:=(public.schools_post_quiz_with_rules(t,c,subject,'Future untimed','',deadline,q,1)->>'id')::uuid;
 begin perform public.schools_post_quiz_with_rules(t,c,subject,'Change published marks','',deadline,q,1,null,null,untimed);
  raise exception 'Published passing rule was editable';exception when insufficient_privilege then null;end;
 queued:=(public.schools_post_timed_quiz(t,c,subject,'Future queued','',deadline,15,q,now()+interval '1 hour')->>'id')::uuid;
 v:=public.schools_assignment_quiz_review(t,timed);
 if jsonb_array_length(v->'results')<>0 then raise exception 'Premature outcomes: %',v;end if;
 perform set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000029',true);
 if public.schools_submit_assignment_quiz(t,untimed,array[1]) is distinct from '{"score":1,"total":1,"status":"pass","passing_marks":1}'::jsonb then raise exception 'Exact passing threshold graded incorrectly';end if;
 perform set_config('request.jwt.claim.sub','00000000-0000-0000-0000-00000000002a',true);
 perform public.schools_start_assignment_quiz(t,timed);
 perform set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000024',true);
 if public.schools_assignment_quiz(t,timed)->'result'<>'null'::jsonb then raise exception 'Student failed before deadline';end if;
 begin perform public.schools_assignment_quiz(t,queued);raise exception 'Queued quiz is visible early';exception when insufficient_privilege then null;end;
end $$;
reset role;
update public.school_students set class_id='00000000-0000-0000-0000-000000000003' where user_id='00000000-0000-0000-0000-000000000026';
update public.school_students set class_id='00000000-0000-0000-0000-000000000009' where user_id='00000000-0000-0000-0000-000000000028';
update public.school_memberships set active=false where user_id='00000000-0000-0000-0000-000000000027';
update public.school_memberships set active=true where user_id='00000000-0000-0000-0000-000000000027';
select set_config('request.jwt.claim.sub','',true);
do $$ begin
 if schools_private.finalize_quiz_non_attempts()<>0 then raise exception 'Cron marked a future quiz';end if;
 if exists(select from schools_private.assignment_quiz_eligibility e join public.school_assignments a on a.id=e.assignment_id
  where a.title in ('Future queued','Pre-existing quiz')) then raise exception 'Premature, or retroactive eligibility';end if;
end $$;
-- Advance the disposable due dates, without waiting one day and without
-- changing real deadline validation or production timers.
alter table public.school_assignments disable trigger schools_assignment_release_time_guard;
update public.school_assignments set scheduled_for=now()-interval '2 minutes' where title='Future queued';
alter table public.school_assignments enable trigger schools_assignment_release_time_guard;
select schools_private.publish_due_assignments();
alter table public.school_assignments disable trigger schools_published_quiz_timer;
update public.school_assignments set due_at=now()-interval '1 minute' where submission_type='quiz';
alter table public.school_assignments enable trigger schools_published_quiz_timer;
update schools_private.assignment_quiz_attempts set started_at=now()-interval '2 minutes',expires_at=now()-interval '1 minute';
do $$ begin
 if auth.uid() is not null then raise exception 'Cron has a JWT';end if;
 if schools_private.finalize_quiz_non_attempts()<>9 or schools_private.finalize_quiz_non_attempts()<>0 then
  raise exception 'Expected nine first-close status records and none on repeat';end if;
 if schools_private.finalize_expired_quizzes()<>1 then raise exception 'Timed start was not separately graded';end if;
 if exists(select from schools_private.assignment_quiz_eligibility e join public.school_assignments a on a.id=e.assignment_id
  where (right(e.student_user_id::text,2) in ('27','28') and a.title in ('Future timed','Future untimed') and e.not_attempted)
    or (right(e.student_user_id::text,2)='26' and a.title<>'Future queued')) then raise exception 'Ineligible pupil was marked or captured';end if;
 if (select count(*) from schools_private.assignment_quiz_eligibility e join public.school_assignments a on a.id=e.assignment_id
   where right(e.student_user_id::text,2) in ('26','27') and a.title='Future queued' and e.not_attempted)<>2 then
  raise exception 'Queued publication failed to include currently eligible pupils';end if;
end $$;
set local role authenticated;
do $$
declare t uuid:='00000000-0000-0000-0000-000000000001'; timed uuid; untimed uuid; v jsonb;
begin
 perform set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000024',true);
 select id into timed from public.school_assignments where title='Future timed';
 v:=public.schools_assignment_quiz(t,timed)->'result';
 if v is distinct from '{"status":"not_attempted","score":null,"total":1,"passing_marks":1}'::jsonb then raise exception 'Student fail not visible or falsely scored: %',v;end if;
 begin perform not_attempted from schools_private.assignment_quiz_eligibility;raise exception 'Snapshot readable';exception when insufficient_privilege then null;end;
 perform set_config('request.jwt.claim.sub','00000000-0000-0000-0000-00000000002a',true);
 v:=public.schools_assignment_quiz(t,timed)->'result';
 if v is distinct from '{"score":0,"total":1,"status":"fail","passing_marks":1}'::jsonb then raise exception 'Started timed attempt incorrectly graded: %',v;end if;
 perform set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000025',true);
 begin perform public.schools_assignment_quiz_review(t,timed);raise exception 'Other subject teacher sees fails';exception when insufficient_privilege then null;end;
 perform set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000021',true);
 select id into untimed from public.school_assignments where title='Future untimed';
 v:=public.schools_assignment_quiz_review(t,untimed)->'results';
 if v->0->>'score'<>'1' or v->0->>'status'<>'pass' or jsonb_array_length(v)<>3 or v->1->>'status'<>'not_attempted' then raise exception 'Genuine score/reviewer failure shape wrong: %',v;end if;
end $$;
rollback;
