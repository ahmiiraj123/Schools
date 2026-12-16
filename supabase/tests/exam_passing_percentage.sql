set role authenticated;
select set_config('qa.role','owner',false);
do $$
declare
 t uuid:='10000000-0000-4000-8000-000000000001'; c uuid:='20000000-0000-4000-8000-000000000001';
 b uuid:='40000000-0000-4000-8000-000000000001'; other uuid:='40000000-0000-4000-8000-000000000002';
 s uuid:='50000000-0000-4000-8000-000000000001'; s2 uuid:='50000000-0000-4000-8000-000000000002';
 u uuid:='30000000-0000-4000-8000-000000000001'; u2 uuid:='30000000-0000-4000-8000-000000000002';
 g uuid; p uuid; p2 uuid; oldpaper uuid; q jsonb;
begin
 g:=public.schools_manage_class_exam(t,b,'create',jsonb_build_object('class_id',c,'name','Midterm','passing_percentage','73.00','papers',jsonb_build_array(
  jsonb_build_object('subject_id',s,'scheduled_at',now()+interval '1 day'),
  jsonb_build_object('subject_id',s2,'scheduled_at',now()+interval '2 days'))));
 if (select passing_percentage from public.school_exam_groups where id=g) is distinct from 73::numeric then
  raise exception 'Passing threshold did not persist';end if;
 begin
  perform public.schools_manage_class_exam(t,b,'create',jsonb_build_object('class_id',c,'name','Invalid','passing_percentage','100.01','papers',jsonb_build_array(jsonb_build_object('subject_id',s,'scheduled_at',now()+interval '1 day'))));
  raise exception 'Accepted an invalid threshold';
 exception when invalid_parameter_value then null;end;
 select id into p from public.school_exams where group_id=g and subject_id=s;
 select id into p2 from public.school_exams where group_id=g and subject_id=s2;
 if public.schools_publish_exam_dates(t,other,g,false)<>0 then raise exception 'Wrong branch schedule published';end if;
 if public.schools_publish_exam_dates(t,b,g,false)<>2 then raise exception 'Schedule publication did not include both subjects';end if;
 if public.schools_publish_exam_dates(t,b,g,false)<>0 then raise exception 'Already-published dates changed';end if;
 if exists(select from public.school_exams where group_id=g and published) then raise exception 'Publishing dates released results';end if;
 -- Leave a second exam unannounced in the same class.
 perform public.schools_manage_class_exam(t,b,'create',jsonb_build_object('class_id',c,'name','Unannounced final','papers',jsonb_build_array(
  jsonb_build_object('subject_id',s,'scheduled_at',now()+interval '3 days'))));
 perform set_config('qa.role','student',false);
 q:=public.schools_exam_feed(t,b,'upcoming');
 if jsonb_array_length(q)<>1 or q->0->>'name' is distinct from 'Midterm' or jsonb_array_length(q->0->'papers')<>2 then raise exception 'Student did not receive dates: %',q;end if;
 if public.schools_exam_feed(t,b,'results')<>'[]'::jsonb then raise exception 'Draft results appeared';end if;
 perform set_config('qa.role','teacher',false);
 q:=public.schools_exam_feed(t,b,'latest');
 if exists(select from jsonb_array_elements(q) z where jsonb_array_length(z->'papers')<>1 or (z->'papers'->0->>'teacher_can_mark')::boolean is distinct from true) then raise exception 'Teacher assignment scope failed: %',q;end if;
 begin perform public.schools_exam_review_action(t,b,p2,'save_mark',jsonb_build_object('student_id',u,'score_percent',70));raise exception 'Wrong subject marked';exception when insufficient_privilege then null;end;
 perform public.schools_exam_review_action(t,b,p,'save_mark',jsonb_build_object('student_id',u,'score_percent',0));
 perform public.schools_exam_review_action(t,b,p,'save_mark',jsonb_build_object('student_id',u2,'score_percent',64));
 perform public.schools_exam_review_action(t,b,p,'submit');
 begin perform public.schools_exam_review_action(t,b,p,'approve');raise exception 'Teacher approved their own results';exception when insufficient_privilege then null;end;
 begin perform public.schools_exam_review_action(t,b,p,'save_mark',jsonb_build_object('student_id',u,'score_percent',70));raise exception 'Pending marks edited';exception when sqlstate '55000' then null;end;
 perform set_config('qa.role','administrator',false);
 begin perform public.schools_manage_class_exam(t,b,'publish',jsonb_build_object('paper_id',p));raise exception 'Non-owner bypassed approval';exception when insufficient_privilege then null;end;
 begin update public.school_exam_results set score_percent=70 where exam_id=p;raise exception 'Direct edit to pending marks accepted';exception when sqlstate '55000' then null;end;
 perform set_config('qa.role','student',false);
 if exists(select from public.schools_exam_paper_marks(t,p)) then raise exception 'Pending marks leaked through published dates';end if;
 perform set_config('qa.role','owner',false);
 q:=public.schools_exam_feed(t,b,'review');
 if q->0->'papers'->0->>'review_state' is distinct from 'pending' then raise exception 'Pending review not found';end if;
 perform public.schools_exam_review_action(t,b,p,'return');
 perform set_config('qa.role','teacher',false);
 perform public.schools_exam_review_action(t,b,p,'save_mark',jsonb_build_object('student_id',u,'score_percent',73));
 perform public.schools_exam_review_action(t,b,p,'submit');
 perform set_config('qa.role','owner',false);
 perform public.schools_exam_review_action(t,b,p,'approve');
 if not exists(select from public.school_exams where id=p and results_published_at is not null) then raise exception 'Approval did not publish results';end if;
 if exists(select from public.school_exams where id=p2 and published) then raise exception 'Approval released another subject';end if;
 perform set_config('qa.role','student',false);
 q:=public.schools_exam_feed(t,b,'results');
 if q->0->>'name' is distinct from 'Midterm' or jsonb_array_length(q->0->'papers')<>1 then raise exception 'Published result missing: %',q;end if;
 if q->0->>'passing_percentage' is distinct from '73.00' then raise exception 'Passing threshold missing from student results: %',q;end if;
 if public.schools_exam_feed('90000000-0000-4000-8000-000000000001',null,'results')<>'[]'::jsonb then raise exception 'Cross-school leak';end if;
 if (select count(*) from public.schools_exam_paper_marks(t,p))<>1 or (select score_percent from public.schools_exam_paper_marks(t,p))<>73 then raise exception 'Incorrect student result';end if;
end $$;

select set_config('qa.role','owner',false);
do $$
declare t uuid:='10000000-0000-4000-8000-000000000001'; b uuid:='40000000-0000-4000-8000-000000000001';
 c uuid:='20000000-0000-4000-8000-000000000001'; s uuid:='50000000-0000-4000-8000-000000000001';
 u uuid:='30000000-0000-4000-8000-000000000001'; p uuid; q jsonb;
begin
 insert into public.school_exams(school_id,class_id,subject_id,name,scheduled_at) values(t,c,s,'Late-marked exam',now()-interval '30 days') returning id into p;
 perform public.schools_manage_class_exam(t,b,'save_mark',jsonb_build_object('paper_id',p,'student_id',u,'score_percent',80));
 perform public.schools_manage_class_exam(t,b,'publish',jsonb_build_object('paper_id',p));
 perform set_config('qa.role','student',false);
 q:=public.schools_exam_feed(t,b,'results');
 if q->0->>'passing_percentage' is not null then raise exception 'Legacy threshold was invented';end if;
 if q->0->>'name' is distinct from 'Late-marked exam' then raise exception 'Results are not ordered by publication time';end if;
end $$;
reset role;
