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

set local role authenticated;
do $$
declare t uuid:='00000000-0000-0000-0000-000000000001'; c uuid:='00000000-0000-0000-0000-000000000003';
 subject uuid:='00000000-0000-0000-0000-000000000005';
 deadline timestamptz:=clock_timestamp()+interval '5 minutes';
 q jsonb:='[{"prompt":"Two plus two?","options":["Three","Four"],"correct_option":1},{"prompt":"One plus one?","options":["Two","Three"],"correct_option":0}]';
 manual_quiz uuid; cron_quiz uuid; late_quiz uuid; zero_quiz uuid; v jsonb; started jsonb;
begin
 perform set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000021',true);
 begin perform public.schools_post_timed_quiz(t,c,subject,'Invalid duration','',deadline,0,q);
  raise exception 'Zero duration accepted';exception when invalid_parameter_value then null;end;
 manual_quiz:=(public.schools_post_timed_quiz(t,c,subject,'Timed manual','',deadline,15,q)->>'id')::uuid;
 cron_quiz:=(public.schools_post_timed_quiz(t,c,subject,'Timed cron','',deadline,15,q)->>'id')::uuid;
 late_quiz:=(public.schools_post_timed_quiz(t,c,subject,'Timed late','',deadline,15,q)->>'id')::uuid;
 zero_quiz:=(public.schools_post_timed_quiz(t,c,subject,'Timed zero','',deadline,15,q)->>'id')::uuid;
 perform set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000026',true);
 begin perform public.schools_start_assignment_quiz(t,manual_quiz);raise exception 'Other roster started quiz';exception when insufficient_privilege then null;end;
 perform set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000024',true);
 v:=public.schools_assignment_quiz(t,manual_quiz);
 if v->>'can_start'<>'true' or v->>'can_submit'<>'false' or v->'questions'<>'[]' or v->>'started_at' is not null
  then raise exception 'Opening quiz started timer or revealed questions: %',v;end if;
 begin perform public.schools_submit_assignment_quiz(t,manual_quiz,array[1,0]);raise exception 'Submitted without Start';exception when invalid_parameter_value then null;end;
 begin perform schools_private.untimed_submit_assignment_quiz(t,manual_quiz,array[1,0]);raise exception 'Legacy bypass callable';exception when insufficient_privilege then null;end;
 started:=public.schools_start_assignment_quiz(t,manual_quiz);
 if started->>'can_submit'<>'true' or started->>'can_start'<>'false' or started->'answers'<>'[null,null]' or started::text like '%correct_option%'
  or (started->>'expires_at')::timestamptz is distinct from deadline then raise exception 'Start, deadline or private question check failed: %',started;end if;
 v:=public.schools_start_assignment_quiz(t,manual_quiz);
 if v->>'started_at' is distinct from started->>'started_at' then raise exception 'Repeated Start reset timer';end if;
 v:=public.schools_save_assignment_quiz_answer(t,manual_quiz,0,1);
 if v->'answers'<>'[1,null]' then raise exception 'Choice not saved: %',v;end if;
 v:=public.schools_assignment_quiz(t,manual_quiz);
 if v->'answers'<>'[1,null]' or v->>'expires_at' is distinct from started->>'expires_at' then raise exception 'Resume lost choice or timer: %',v;end if;
 v:=public.schools_submit_assignment_quiz(t,manual_quiz,array[1,0]);
 if v <> '{"score":1,"total":2}'::jsonb then raise exception 'Untrusted final choices changed score: %',v;end if;
 if public.schools_submit_assignment_quiz(t,manual_quiz,null) <> v then raise exception 'Final retry did not return same score';end if;
 begin perform questions from schools_private.assignment_quiz_keys;raise exception 'Private key read';exception when insufficient_privilege then null;end;
 perform public.schools_start_assignment_quiz(t,cron_quiz);
 perform public.schools_save_assignment_quiz_answer(t,cron_quiz,0,1);
 perform public.schools_start_assignment_quiz(t,late_quiz);
 perform public.schools_start_assignment_quiz(t,zero_quiz);
end $$;
reset role;
update schools_private.assignment_quiz_attempts set started_at=now()-interval '2 minutes',expires_at=now()-interval '1 minute'
 where assignment_id in (select id from public.school_assignments where title in ('Timed cron','Timed late','Timed zero'));
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000024',true);
do $$ declare t uuid; a_id uuid; v jsonb;begin
 select school_id,id into t,a_id from public.school_assignments where title='Timed late';
 v:=public.schools_save_assignment_quiz_answer(t,a_id,0,1);
 if v->'result'<>'{"score":0,"total":2}' or v->'answers'<>'[null,null]' or v->>'can_submit'<>'false' then raise exception 'Late pick accepted or record incorrect: %',v;end if;
end $$;
reset role;
select set_config('request.jwt.claim.sub','',true);
do $$ begin
 if auth.uid() is not null then raise exception 'Fixture cron still has a JWT';end if;
 if schools_private.finalize_expired_quizzes()<>2 or schools_private.finalize_expired_quizzes()<>0 then raise exception 'Cron did not finalize exactly two attempts idempotently';end if;
 if (select r.score from schools_private.assignment_quiz_results r join public.school_assignments a on a.school_id=r.school_id and a.id=r.assignment_id where a.title='Timed cron')<>1
  or (select r.score from schools_private.assignment_quiz_results r join public.school_assignments a on a.school_id=r.school_id and a.id=r.assignment_id where a.title='Timed zero')<>0
 then raise exception 'Cron incorrectly graded saved or empty selections';end if;
 if (select count(*) from schools_private.assignment_audit where actor_user_id='00000000-0000-0000-0000-000000000024' and action='submitted')<>4 then
  raise exception 'Cron audit is missing verified attempt actor';end if;
end $$;
rollback;
