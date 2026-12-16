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

insert into public.school_settings(school_id,timezone,currency,language,brand_name) values('00000000-0000-0000-0000-000000000001','Asia/Karachi','GBP','en','Fixture');
insert into public.school_memberships(school_id,user_id,role,active) values
 ('00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000020','parent',true);

do $$
declare t uuid:='00000000-0000-0000-0000-000000000001'; old_class uuid:='00000000-0000-0000-0000-000000000003'; current_class uuid:='00000000-0000-0000-0000-000000000009';
 subject uuid:='00000000-0000-0000-0000-000000000005'; teacher uuid:='00000000-0000-0000-0000-000000000021';
 pupil uuid:='00000000-0000-0000-0000-000000000022'; peer uuid:='00000000-0000-0000-0000-000000000023';
 present_l uuid:=gen_random_uuid(); late_l uuid:=gen_random_uuid(); absent_l uuid:=gen_random_uuid(); leave_l uuid:=gen_random_uuid(); draft_l uuid:=gen_random_uuid(); pending_l uuid:=gen_random_uuid(); pending_abs_l uuid:=gen_random_uuid(); peer_l uuid:=gen_random_uuid();
 tomorrow date:=(statement_timestamp() at time zone 'Asia/Karachi')::date+1; v jsonb;
begin
 insert into public.school_lessons(school_id,id,class_id,subject_id,teacher_user_id,begins_at,ends_at,room) values
  (t,present_l,old_class,subject,teacher,'2024-01-31 19:05+00','2024-01-31 20:00+00','fixture'),
  (t,late_l,old_class,subject,teacher,'2024-02-02 04:00+00','2024-02-02 05:00+00','fixture'),
  (t,absent_l,old_class,subject,teacher,'2024-02-03 04:00+00','2024-02-03 05:00+00','fixture'),
  (t,pending_abs_l,old_class,subject,teacher,'2024-02-03 06:00+00','2024-02-03 07:00+00','fixture'),
  (t,leave_l,old_class,subject,teacher,'2024-02-04 04:00+00','2024-02-04 05:00+00','fixture'),
  (t,pending_l,old_class,subject,teacher,'2024-02-04 07:00+00','2024-02-04 08:00+00','fixture'),
  (t,draft_l,old_class,subject,teacher,'2024-02-05 04:00+00','2024-02-05 05:00+00','fixture'),
  (t,peer_l,old_class,subject,teacher,'2024-02-07 04:00+00','2024-02-07 05:00+00','fixture');
 insert into schools_private.lesson_attendance(school_id,lesson_id,student_id,status,marked_by,teacher_draft) values
  (t,present_l,pupil,'present',teacher,false),(t,late_l,pupil,'late',teacher,false),
  (t,absent_l,pupil,'absent',teacher,true),(t,pending_abs_l,pupil,'present',teacher,true),(t,pending_l,pupil,'absent',teacher,true),(t,draft_l,pupil,'present',teacher,true),(t,peer_l,peer,'absent',teacher,false);
 insert into schools_private.lesson_attendance_publications(school_id,lesson_id,pupil_ids,published_at) values
  (t,present_l,array[pupil],'2024-02-01 20:00+00'),(t,absent_l,array[pupil],'2024-02-03 20:00+00'),
  (t,leave_l,array[pupil],'2024-02-04 20:00+00'),(t,peer_l,array[peer],'2024-02-07 20:00+00');
 insert into schools_private.student_leave(school_id,student_id,leave_day,starts_at,ends_at,status,reviewed_at)
 values(t,pupil,'2024-02-04','2024-02-04 03:00+00','2024-02-04 06:00+00','approved','2024-02-04 02:00+00');
 insert into public.school_attendance values(t,pupil,'2024-02-01','absent'),(t,pupil,'2024-02-06','present'),(t,pupil,tomorrow,'absent');
 update public.school_students set class_id=current_class where school_id=t and id=pupil;
 set local role authenticated;
 perform set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000024',true);
 v:=public.schools_my_attendance_summary(t,'month','2024-02-14');
 if jsonb_array_length(v->'days')<>29 or v->>'start_date'<>'2024-02-01' or v->>'end_date'<>'2024-02-29'
  or v->>'time_zone'<>'Asia/Karachi' or (v->>'attendance_percent')::numeric<>75 or (v->>'marked_days')::numeric<>4
  or (v->>'excused')::numeric<>1 or v->'days'->0->>'status'<>'present' or v->'days'->1->>'status'<>'late'
  or v->'days'->2->>'status'<>'absent' or v->'days'->3->>'status'<>'excused' or v->'days'->4->>'status'<>'unmarked'
  or v->'days'->5->>'status'<>'present' or v->'days'->6->>'status'<>'unmarked' then
  raise exception 'Wrong localized month or incorrect attendance visibility (attendance and approved leave alongside hidden drafts): %',v;end if;
 v:=public.schools_my_attendance_summary(t,'week','2024-02-01');
 if v->>'start_date'<>'2024-01-29' or v->>'end_date'<>'2024-02-04' or (v->>'attendance_percent')::numeric<>66.67
  then raise exception 'Wrong Monday to Sunday rollup: %',v;end if;
 v:=public.schools_my_attendance_summary(t,'year','2024-02-01');
 if v->'days'<>'[]' or (v->>'attendance_percent')::numeric<>75 then raise exception 'Wrong year rollup: %',v;end if;
 v:=public.schools_my_attendance_summary(t,'month','2024-04-05');
 if v->'attendance_percent' is distinct from 'null'::jsonb or (v->>'marked_days')::numeric<>0 then raise exception 'Empty period falsely gave attendance: %',v;end if;
 v:=public.schools_my_attendance_summary(t,'month',tomorrow);
 if (v->>'absent')::numeric<>0 or not (v->'days' @> jsonb_build_array(jsonb_build_object('date',tomorrow,'status','future')))
  then raise exception 'Future mark leaked or miscounted: %',v;end if;
 begin perform public.schools_my_attendance_summary('00000000-0000-0000-0000-000000000099','month',tomorrow);
  raise exception 'Unrelated school attendance visible';exception when insufficient_privilege then null;end;
 begin perform public.schools_my_attendance_summary(t,'all','2024-02-05');
  raise exception 'Unbounded request accepted';exception when invalid_parameter_value then null;end;
 perform set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000020',true);
 begin perform public.schools_my_attendance_summary(t);
  raise exception 'Owner/parent-only account accessed pupil summary';exception when insufficient_privilege then null;end;
end $$;
rollback;
