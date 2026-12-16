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
 subject uuid:='00000000-0000-0000-0000-000000000005'; other_sub uuid:='00000000-0000-0000-0000-000000000006';
 pupil uuid:='00000000-0000-0000-0000-000000000022'; deadline timestamptz:=now()+interval '1 day';
 q jsonb:='[{"prompt":"Two plus two?","options":["Three","Four"],"correct_option":1},{"prompt":"One plus one?","options":["Two","Three"],"correct_option":0}]';
 quiz uuid; queue uuid; paper uuid; online_id uuid; v jsonb; target uuid;
begin
 perform set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000021',true);
 begin perform public.schools_post_assignment(t,c,other_sub,'Wrong subject','',deadline,null,null,'quiz',q);
  raise exception 'Cross-subject authoring allowed';exception when insufficient_privilege then null;end;
 quiz:=(public.schools_post_assignment(t,c,subject,'A quiz','',deadline,null,null,'quiz',q)->>'id')::uuid;
 queue:=(public.schools_post_assignment(t,c,subject,'Queued quiz','',deadline,now()+interval '1 hour',null,'quiz',q)->>'id')::uuid;
 paper:=(public.schools_post_assignment(t,c,subject,'Paper','',deadline,null,null,'physical')->>'id')::uuid;
 online_id:=(public.schools_post_assignment(t,c,subject,'Written','',deadline)->>'id')::uuid;
 begin perform public.schools_post_assignment(t,c,subject,'Change key','',deadline,null,quiz,'quiz',q);
  raise exception 'Published key edit allowed';exception when insufficient_privilege then null;end;
 begin update public.school_assignments set published=false where school_id=t and id=quiz;
  raise exception 'Direct quiz patch allowed';exception when insufficient_privilege then null;end;
 perform set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000020',true);
 if (public.schools_assignment_quiz_review(t,quiz)->'questions'->0->>'correct_option') <> '1' then raise exception 'Owner review unavailable';end if;
 if public.schools_post_assignment(t,c,subject,'Owner authored quiz','',deadline,null,null,'quiz',q)->>'submission_type'<>'quiz'
  then raise exception 'Owner cannot author quiz';end if;
 perform set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000026',true);
 begin perform public.schools_assignment_quiz(t,quiz);raise exception 'Other roster reads quiz';exception when insufficient_privilege then null;end;

 perform set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000024',true);
 begin perform public.schools_assignment_quiz(t,queue);raise exception 'Queued quiz exposed';exception when insufficient_privilege then null;end;
 begin perform public.schools_assignment_quiz_review(t,quiz);raise exception 'Student can review keys';exception when insufficient_privilege then null;end;
 begin perform questions from schools_private.assignment_quiz_keys;raise exception 'Private keys readable';exception when insufficient_privilege then null;end;
 v:=public.schools_assignment_quiz(t,quiz);
 if v::text like '%correct_option%' or v->>'can_submit'<>'true' or jsonb_array_length(v->'questions')<>2 then raise exception 'Unsafe or incomplete quiz: %',v;end if;
 foreach target in array array[paper,quiz] loop
  begin insert into public.school_assignment_submissions(school_id,class_id,assignment_id,student_id,response) values(t,c,target,pupil,'Denied');
   raise exception 'Direct text submission to wrong assignment mode';exception when insufficient_privilege then null;end;
 end loop;
 insert into public.school_assignment_submissions(school_id,class_id,assignment_id,student_id,response) values(t,c,online_id,pupil,'Written response');
 begin perform public.schools_submit_assignment_quiz(t,quiz,array[2,0]);raise exception 'Invalid option accepted';exception when invalid_parameter_value then null;end;
 v:=public.schools_submit_assignment_quiz(t,quiz,array[1,1]);
 if v <> '{"score":1,"total":2}'::jsonb then raise exception 'Incorrect score: %',v;end if;
 v:=public.schools_assignment_quiz(t,quiz);
 if v::text like '%correct_option%' or v->>'can_submit'<>'false' or v->'result'<>'{"score":1,"total":2}'::jsonb then raise exception 'Incorrect quiz receipt: %',v;end if;
 begin perform public.schools_submit_assignment_quiz(t,quiz,array[1,0]);raise exception 'Second final attempt accepted';exception when unique_violation then null;end;

 perform set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000025',true);
 if exists(select from public.school_assignment_submissions where assignment_id in (quiz,online_id)) then raise exception 'Other subject teacher read responses';end if;
 begin perform public.schools_assignment_quiz_review(t,quiz);raise exception 'Other subject teacher reviewed quiz';exception when insufficient_privilege then null;end;
 perform set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000021',true);
 if (public.schools_assignment_quiz_review(t,quiz)->'results'->0->>'score')<>'1' then raise exception 'Linked teacher missing quiz result';end if;
end $$;
reset role;
update public.school_memberships set active=false where user_id='00000000-0000-0000-0000-000000000024';
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000024',true);
do $$ begin
 if exists(select from public.school_assignment_submissions) then raise exception 'Blocked student sees responses';end if;
end $$;
rollback;
