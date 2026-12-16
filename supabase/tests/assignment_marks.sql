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
 subject uuid:='00000000-0000-0000-0000-000000000005'; pupil uuid:='00000000-0000-0000-0000-000000000022';
 other_pupil uuid:='00000000-0000-0000-0000-000000000023'; deadline timestamptz:=now()+interval '1 day';
 paper uuid; online uuid; scheduled uuid; v jsonb;
begin
 perform set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000021',true);
 begin perform public.schools_post_marked_assignment(t,c,subject,'Bad marks','',deadline,null,'physical',20,21);
  raise exception 'Passing mark above total allowed';exception when invalid_parameter_value then null;end;
 paper:=(public.schools_post_marked_assignment(t,c,subject,'Paper','',deadline,null,'physical',20,10)->>'id')::uuid;
 online:=(public.schools_post_marked_assignment(t,c,subject,'Written','',deadline,null,'online',100,55.50)->>'id')::uuid;
 v:=public.schools_post_marked_assignment(t,c,subject,'Scheduled','',deadline,now()+interval '1 hour','physical',10,5);
 if v->>'published' is distinct from 'false' or v->>'total_marks' is distinct from '10' then raise exception 'Schedule changed: %',v;end if;
 scheduled:=(v->>'id')::uuid;
 begin perform public.schools_assignment_gradebook(t,scheduled);raise exception 'Unreleased gradebook accessible';exception when insufficient_privilege then null;end;
 begin update public.school_assignments set assignment_pass_marks=1 where school_id=t and id=paper;
  raise exception 'Stored threshold can be changed directly';exception when sqlstate '55000' then null;end;
 v:=public.schools_assignment_gradebook(t,paper);
 if v->'rows'->0->>'status' is distinct from 'ungraded' or v->>'total' is distinct from '20' or v->>'can_grade' is distinct from 'true' then
  raise exception 'Ungraded paper incorrect: %',v;end if;
 begin perform public.schools_save_assignment_grade(t,online,pupil,60);raise exception 'Online grade without submission';exception when invalid_parameter_value then null;end;
 begin perform public.schools_save_assignment_grade(t,paper,pupil,20.01);raise exception 'Over-total grade accepted';exception when invalid_parameter_value then null;end;
 begin perform public.schools_save_assignment_grade(t,paper,other_pupil,20);raise exception 'Cross-class grade accepted';exception when insufficient_privilege then null;end;
 if public.schools_save_assignment_grade(t,paper,pupil,9.99)->>'status' is distinct from 'fail'
  or public.schools_save_assignment_grade(t,paper,pupil,10)->>'status' is distinct from 'pass' then raise exception 'Pass boundary incorrect';end if;
 perform set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000025',true);
 begin perform public.schools_assignment_gradebook(t,paper);raise exception 'Different subject teacher read grades';exception when insufficient_privilege then null;end;
 begin perform public.schools_save_assignment_grade(t,paper,pupil,18);raise exception 'Different subject teacher wrote grade';exception when insufficient_privilege then null;end;
 perform set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000024',true);
 v:=public.schools_assignment_gradebook(t,paper);
 if v->'rows'->0->>'status' is distinct from 'pass' or v->>'can_grade' is distinct from 'false' then raise exception 'Pupil grade not visible: %',v;end if;
 insert into public.school_assignment_submissions(school_id,class_id,assignment_id,student_id,response) values(t,c,online,pupil,'Written work');
 begin perform public.schools_save_assignment_grade(t,paper,pupil,19);raise exception 'Pupil wrote own grade';exception when insufficient_privilege then null;end;
 perform set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000026',true);
 begin perform public.schools_assignment_gradebook(t,paper);raise exception 'Unrelated pupil read grade';exception when insufficient_privilege then null;end;
 perform set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000021',true);
 if public.schools_save_assignment_grade(t,online,pupil,55.5)->>'status' is distinct from 'pass' then raise exception 'Written grade incorrect';end if;
end $$;
rollback;
