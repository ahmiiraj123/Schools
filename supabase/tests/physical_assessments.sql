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

insert into auth.users values ('00000000-0000-0000-0000-000000000027'),('00000000-0000-0000-0000-000000000028'),('00000000-0000-0000-0000-000000000029');
insert into public.school_memberships(school_id,user_id,role,active) values
 ('00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000027','parent',true),
 ('00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000028','parent',true);
insert into schools_private.guardians(school_id,student_id,guardian_user_id,verified_at) values
 ('00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000022','00000000-0000-0000-0000-000000000027',now());
insert into public.school_students(school_id,id,class_id,student_number,display_name,user_id) values
 ('00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000030','00000000-0000-0000-0000-000000000003','S3','Second pupil',null),
 ('00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000031','00000000-0000-0000-0000-000000000003','S4','Third pupil',null);

set local role authenticated;
do $$
declare t uuid:='00000000-0000-0000-0000-000000000001'; c uuid:='00000000-0000-0000-0000-000000000003';
 subject uuid:='00000000-0000-0000-0000-000000000005'; other_sub uuid:='00000000-0000-0000-0000-000000000006';
 pupil uuid:='00000000-0000-0000-0000-000000000022'; outside uuid:='00000000-0000-0000-0000-000000000023';
 missed uuid:='00000000-0000-0000-0000-000000000030'; pending uuid:='00000000-0000-0000-0000-000000000031';
 q jsonb:='[{"prompt":"Two plus two?","options":["Three","Four"],"correct_option":1}]';
 entries jsonb:=jsonb_build_array(jsonb_build_object('student_id',pupil,'marks',0),jsonb_build_object('student_id',missed,'missed',true));
 draft uuid; online uuid; v jsonb; rev timestamptz; updated timestamptz;
begin
 perform set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000021',true);
 begin perform public.schools_save_physical_assessment(t,c,other_sub,'Wrong subject',current_date,20,10,'[]');
  raise exception 'Wrong subject teacher authored';exception when insufficient_privilege then null;end;
 begin perform public.schools_save_physical_assessment(t,c,subject,'Future',current_date+2,20,10,'[]');
  raise exception 'Future in-class test accepted';exception when invalid_parameter_value then null;end;
 draft:=(public.schools_save_physical_assessment(t,c,subject,'In-class maths',current_date-2,20,10,'[]')->>'id')::uuid;
 online:=(public.schools_post_quiz_with_rules(t,c,subject,'Online maths','',now()+interval '1 day',q,1)->>'id')::uuid;
 v:=public.schools_physical_assessment(t,draft);
 rev:=(v->>'updated_at')::timestamptz;
 if jsonb_array_length(v->'entries')<>3 or v->>'recorded_count'<>'0' then raise exception 'Draft roster shape incorrect: %',v;end if;
 begin perform public.schools_save_physical_assessment(t,c,subject,'In-class maths',current_date-2,20,10,
  jsonb_build_array(jsonb_build_object('student_id',outside,'marks',20)),false,draft,rev);
  raise exception 'Different class pupil accepted';exception when insufficient_privilege then null;end;
 begin perform public.schools_save_physical_assessment(t,c,subject,'In-class maths',current_date-2,20,10,entries,false,draft,rev-interval '1 second');
  raise exception 'Stale revision accepted';exception when serialization_failure then null;end;
 begin perform public.schools_save_physical_assessment(t,c,subject,'In-class maths',current_date-2,20,10,entries,false,draft);
  raise exception 'Undated draft revision accepted';exception when serialization_failure then null;end;
 perform public.schools_save_physical_assessment(t,c,subject,'In-class maths',current_date-2,20,10,entries,false,draft,rev);
 v:=public.schools_physical_assessment(t,draft);
 updated:=(v->>'updated_at')::timestamptz;
 if v->>'recorded_count'<>'2' or not (v->'entries' @> '[{"marks":0,"status":"fail"},{"marks":null,"status":"missed"},{"marks":null,"status":"not_recorded"}]')
  then raise exception 'Zero, missed, or unrecorded conflated: %',v;end if;
 perform set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000024',true);
 if public.schools_assessment_performance(t) <> '[]' then raise exception 'Draft exposed to pupil';end if;
 begin perform public.schools_physical_assessment(t,draft);raise exception 'Pupil accessed roster editor';exception when insufficient_privilege then null;end;
 perform public.schools_submit_assignment_quiz(t,online,array[1]);
 perform set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000027',true);
 v:=public.schools_assessment_performance(t,null,pupil);
 if jsonb_array_length(v)<>1 or v->0->>'source'<>'online' then raise exception 'Draft exposed or verified guardian missing online result: %',v;end if;
 perform set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000020',true);
 begin perform public.schools_save_physical_assessment(t,c,subject,'In-class maths',current_date-2,20,10,entries,true,draft,updated);
  raise exception 'Published incomplete roster';exception when invalid_parameter_value then null;end;
 entries:=entries||jsonb_build_array(jsonb_build_object('student_id',pending,'marks',10));
 perform public.schools_save_physical_assessment(t,c,subject,'In-class maths',current_date-2,20,10,entries,true,draft,updated);
 begin perform public.schools_save_physical_assessment(t,c,subject,'In-class maths',current_date-2,20,10,entries,false,draft);
  raise exception 'Published register updated';exception when insufficient_privilege then null;end;
 perform set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000025',true);
 if public.schools_physical_assessments(t)<>'[]' or public.schools_assessment_performance(t,null,pupil)<>'[]' then
  raise exception 'Same-class different-subject teacher accessed performance';end if;
 perform set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000021',true);
 v:=public.schools_assessment_performance(t,null,pupil);
 if jsonb_array_length(v)<>2 or v->0->>'status'<>'pass' or v->1->>'status'<>'fail' or (v->1->>'marks')::numeric<>0 then
  raise exception 'Combined results or newest-first sort incorrect: %',v;end if;
 if jsonb_array_length(public.schools_assessment_performance(t,null,pupil,1,1))<>1 then raise exception 'Stable pagination missing';end if;
 perform set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000024',true);
 if jsonb_array_length(public.schools_assessment_performance(t))<>2 or public.schools_assessment_performance(t,null,missed)<>'[]' then
  raise exception 'Student view not limited to own results';end if;
 v:=public.schools_my_in_class_results(t,1,0);
 if jsonb_array_length(v)<>1 or v->0->>'source'<>'physical' or v->0->>'student_id'<>pupil::text
  or (v->0->>'marks')::numeric<>0 or v->0->>'status'<>'fail'
  or public.schools_my_in_class_results(t,1,1)<>'[]' then raise exception 'Wrong student Learning results: %',v;end if;
 perform set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000026',true);
 if public.schools_my_in_class_results(t)<>'[]' then raise exception 'Unrelated student saw the class results';end if;
 perform set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000021',true);
 begin perform public.schools_my_in_class_results(t);raise exception 'Teacher opened the student-only route';exception when insufficient_privilege then null;end;

 perform set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000028',true);
 if public.schools_assessment_performance(t,null,pupil)<>'[]' then raise exception 'Unverified guardian saw results';end if;
 perform set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000027',true);
 if jsonb_array_length(public.schools_assessment_performance(t,null,pupil))<>2
   or public.schools_assessment_performance(t,null,missed)<>'[]' or public.schools_assessment_performance(t)<>'[]' then
  raise exception 'Guardian did not get only explicit authorized pupil';end if;
 begin perform marks from schools_private.physical_assessment_pupils;raise exception 'Private marks accessible';exception when insufficient_privilege then null;end;
end $$;
reset role;
update public.school_students set class_id='00000000-0000-0000-0000-000000000009' where user_id='00000000-0000-0000-0000-000000000024';
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000024',true);
do $$ begin
 if jsonb_array_length(public.schools_assessment_performance('00000000-0000-0000-0000-000000000001'))<>2 then
  raise exception 'Moving classes erased own prior performance';end if;
end $$;
rollback;
