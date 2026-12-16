begin;
do $$
declare
 t uuid:=gen_random_uuid(); other_t uuid:=gen_random_uuid(); owner_id uuid:=gen_random_uuid();
 teacher_id uuid:=gen_random_uuid(); guardian uuid:=gen_random_uuid(); br uuid:=gen_random_uuid();
 br2 uuid:=gen_random_uuid(); a uuid:=gen_random_uuid(); b uuid:=gen_random_uuid(); c uuid:=gen_random_uuid();
 outside uuid:=gen_random_uuid(); unused uuid:=gen_random_uuid(); moving uuid:=gen_random_uuid();
 linked uuid:=gen_random_uuid(); guarded uuid:=gen_random_uuid(); marked uuid:=gen_random_uuid(); quiz_started uuid:=gen_random_uuid();
 subj uuid:=gen_random_uuid(); quiz uuid:=gen_random_uuid(); homework uuid:=gen_random_uuid(); exam uuid:=gen_random_uuid(); ctx jsonb; changed jsonb;
begin
 insert into auth.users(id) values(owner_id),(teacher_id),(guardian);
 insert into public.schools(id,name,slug,status) values(t,'Fixture school','fixture-student-actions','active'),(other_t,'Other school','fixture-student-actions-other','active');
 insert into public.school_memberships(school_id,user_id,role,active) values(t,owner_id,'owner',true),(t,teacher_id,'teacher',true);
 insert into public.school_branches(school_id,id,name) values(t,br,'Main'),(t,br2,'Other'),(other_t,br,'Outside');
 insert into public.school_classes(school_id,id,branch_id,name,academic_year) values
 (t,a,br,'Grade 1','2026'),(t,b,br,'Grade 2','2026'),(t,c,br2,'Grade 3','2026'),(other_t,outside,br,'Outside grade','2026');
 insert into public.school_students(school_id,id,class_id,user_id,student_number,display_name) values
 (t,unused,a,null,'1','Unused'),(t,moving,a,null,'2','Moving'),(t,linked,a,teacher_id,'3','Linked'),
 (t,guarded,a,null,'4','Guarded'),(t,marked,a,null,'5','Marked'),(t,quiz_started,a,null,'6','Quiz attempt');
 insert into schools_private.guardians(school_id,student_id,guardian_user_id,verified_at) values(t,guarded,guardian,now());
 insert into public.school_attendance(school_id,student_id,day,status) values(t,marked,current_date,'present'),(t,moving,current_date,'present');
 insert into public.school_subjects(school_id,id,name) values(t,subj,'Subject');
 insert into public.school_assignments(school_id,id,class_id,subject_id,title,instructions,submission_type,duration_minutes,due_at,published)
 values(t,quiz,a,subj,'Quiz fixture','','quiz',15,now()+interval '1 day',true);
 insert into public.school_assignments(school_id,id,class_id,subject_id,title,instructions,due_at,published) values(t,homework,a,subj,'Homework','',now()+interval '1 day',true);
 perform set_config('request.jwt.claim.sub',owner_id::text,true);
 insert into public.school_assignment_submissions(school_id,class_id,assignment_id,student_id,response) values(t,a,homework,moving,'Pupil answer');
 insert into public.school_exams(school_id,id,class_id,subject_id,name,scheduled_at,published) values(t,exam,a,subj,'Exam',now(),true);
 insert into public.school_exam_results(school_id,class_id,exam_id,student_id,score_percent) values(t,a,exam,moving,90);
 insert into schools_private.assignment_quiz_attempts(school_id,assignment_id,student_id,class_id,actor_user_id,started_at,expires_at,answers)
 values(t,quiz,quiz_started,a,teacher_id,now(),now()+interval '15 min',array[null::int]);

 perform set_config('request.jwt.claim.sub',teacher_id::text,true);
 set local role authenticated;
 begin
  perform public.schools_manage_student_record(t,moving); raise exception 'teacher viewed management context';
 exception when insufficient_privilege then null; end;
 perform set_config('request.jwt.claim.sub',owner_id::text,true);
 ctx:=public.schools_manage_student_record(t,moving);
 if ctx->>'class_id'<>a::text or jsonb_array_length(ctx->'classes')<>1 or ctx#>>'{classes,0,id}'<>b::text then
  raise exception 'wrong context %',ctx; end if;
 begin
  perform public.schools_manage_student_record(t,moving,'move',outside,a); raise exception 'cross-school move';
 exception when invalid_parameter_value then null; end;
 begin
  perform public.schools_manage_student_record(t,moving,'move',c,a); raise exception 'cross-branch move';
 exception when invalid_parameter_value then null; end;
 begin
  perform public.schools_manage_student_record(t,moving,'move',b,c); raise exception 'no stale protection on move';
 exception when serialization_failure then null; end;
 begin
  perform public.schools_manage_student_record(t,unused,'delete',null,b); raise exception 'no stale protection on delete';
 exception when serialization_failure then null; end;
 changed:=public.schools_manage_student_record(t,moving,'move',b,a);
 if changed->>'class_id'<>b::text then raise exception 'wrong move response';end if;

 foreach moving in array array[linked,guarded,marked,quiz_started] loop
  begin
   perform public.schools_manage_student_record(t,moving,'delete',null,a); raise exception 'used student deleted';
  exception when foreign_key_violation then null; end;
 end loop;
 changed:=public.schools_manage_student_record(t,unused,'delete',null,a);
 if changed->>'student_id'<>unused::text then raise exception 'wrong delete response';end if;
 reset role;
 if (select count(*) from public.school_students where school_id=t)<>5
  or (select count(*) from schools_private.student_class_history where school_id=t)<>6
  or (select count(*) from public.school_attendance where school_id=t)<>2
  or exists(select from public.school_student_progression where school_id=t)
  or (select count(*) from schools_private.audit_log where school_id=t and action in ('student.class_moved','student.unused_deleted'))<>2 then
  raise exception 'move or delete modified history or failed to audit';end if;
 if not exists(select from public.school_assignment_submissions where school_id=t and class_id=a and assignment_id=homework and response='Pupil answer')
  or not exists(select from public.school_exam_results where school_id=t and class_id=a and exam_id=exam and score_percent=90)
  or not exists(select from public.school_students where school_id=t and student_number='2' and class_id=b) then
  raise exception 'lost historical schoolwork or changed student identity';end if;
 if exists(select from schools_private.student_class_history where school_id=t and student_id=unused) then
  raise exception 'unused baseline history not removed';end if;
end $$;
rollback;
