set role authenticated;
select set_config('qa.role','teacher',false);
do $$
declare t constant uuid:='10000000-0000-4000-8000-000000000001'; b constant uuid:='40000000-0000-4000-8000-000000000001';
 b2 constant uuid:='40000000-0000-4000-8000-000000000002'; t2 constant uuid:='10000000-0000-4000-8000-000000000002';
 u constant uuid:='30000000-0000-4000-8000-000000000001'; u2 constant uuid:='30000000-0000-4000-8000-000000000002';
 foreign_u constant uuid:='30000000-0000-4000-8000-000000000003'; s2 constant uuid:='50000000-0000-4000-8000-000000000002';
 p uuid; p2 uuid; legacy uuid; v jsonb; feed jsonb; change jsonb; one jsonb; stamp timestamptz; schedule timestamptz; n integer;
begin
 select id,results_published_at,schedule_published_at into p,stamp,schedule from public.school_exams where name='Midterm' and published;
 select id into p2 from public.school_exams where name='Midterm' and subject_id=s2;
 one:=jsonb_build_object('student_id',u,'score_percent',76.25);
 change:=jsonb_build_object('reason','Paper was rechecked','changes',jsonb_build_array(one,jsonb_build_object('student_id',u2,'score_percent',64.75)));
 begin
  perform public.schools_exam_result_correction(t,b,p,'submit',change||'{"reason":"   "}');raise exception 'Missing reason accepted';
 exception when invalid_parameter_value then null;end;
 begin
  perform public.schools_exam_result_correction(t,b,p,'submit',jsonb_set(change,'{changes,0,student_id}',to_jsonb(foreign_u)));raise exception 'Wrong pupil accepted';
 exception when invalid_parameter_value then null;end;
 begin
  perform public.schools_exam_result_correction(t,b2,p,'submit',change);raise exception 'Wrong branch accepted';
 exception when insufficient_privilege then null;end;
 begin
  perform public.schools_exam_result_correction(t2,null,p,'submit',change);raise exception 'Wrong school accepted';
 exception when insufficient_privilege then null;end;
 begin
  perform public.schools_exam_result_correction(t,b,p2,'submit',change);raise exception 'Wrong subject accepted';
 exception when insufficient_privilege then null;end;
 v:=public.schools_exam_result_correction(t,b,p,'submit',change);
 if v->>'state' is distinct from 'pending' or jsonb_array_length(v->'changes')<>2 or
  not exists(select from jsonb_array_elements(v->'changes') c where c->>'student_id'=u::text and (c->>'previous_score_percent')::numeric=73)
 then raise exception 'Wrong correction snapshot: %',v;end if;
 if public.schools_exam_result_correction(t,b,p,'submit',change)->>'id' is distinct from v->>'id' then raise exception 'Retry switched correction';end if;
 begin
  perform public.schools_exam_result_correction(t,b,p,'submit',change||'{"reason":"Other reason"}');raise exception 'Concurrent pending proposal accepted';
 exception when object_not_in_prerequisite_state then null;end;
 begin
  perform public.schools_exam_result_correction(t,b,p,'approve',jsonb_build_object('correction_id',v->>'id'));raise exception 'Teacher approved';
 exception when insufficient_privilege then null;end;
 perform set_config('qa.role','student',false);
 if (select score_percent from public.schools_exam_paper_marks(t,p))<>73 then raise exception 'Pending mark leaked';end if;
 feed:=public.schools_exam_feed(t,b,'results');
 if exists(select from jsonb_array_elements(feed) g cross join lateral jsonb_array_elements(g->'papers') q where q ? 'correction_state' and q->>'correction_state' is not null)
 then raise exception 'Correction leaked through student feed';end if;
 begin
  perform public.schools_exam_result_correction(t,b,p,'read');raise exception 'Pupil read correction';
 exception when insufficient_privilege then null;end;
 perform set_config('qa.role','administrator',false);
 begin
  perform public.schools_exam_result_correction(t,b,p,'approve',jsonb_build_object('correction_id',v->>'id'));raise exception 'Nonowner approved';
 exception when insufficient_privilege then null;end;
 perform set_config('qa.role','owner',false);
 feed:=public.schools_exam_feed(t,b,'review');
 if not exists(select from jsonb_array_elements(feed) g cross join lateral jsonb_array_elements(g->'papers') q where q->>'id'=p::text and q->>'correction_state'='pending')
 then raise exception 'Owner review feed missing correction: %',feed;end if;
 v:=public.schools_exam_result_correction(t,b,p,'return',jsonb_build_object('correction_id',v->>'id'));
 if v->>'state' is distinct from 'returned' then raise exception 'Return failed';end if;
 if (select score_percent from public.school_exam_results where exam_id=p and student_id=u)<>73 then raise exception 'Return altered marks';end if;
 perform set_config('qa.role','teacher',false);
 v:=public.schools_exam_result_correction(t,b,p,'submit',change);
 perform set_config('qa.role','owner',false);
 begin
  perform public.schools_exam_result_correction(t,b,p,'approve',jsonb_build_object('correction_id',v->>'id'));raise exception 'Dual-role actor approved own correction';
 exception when insufficient_privilege then null;end;
 perform set_config('qa.actor','70000000-0000-4000-8000-000000000002',false);
 v:=public.schools_exam_result_correction(t,b,p,'approve',jsonb_build_object('correction_id',v->>'id'));
 if v->>'state' is distinct from 'approved' then raise exception 'Approval failed';end if;
 select count(*) into n from public.school_exam_results where exam_id=p and
  ((student_id=u and score_percent=76.25) or (student_id=u2 and score_percent=64.75));
 if n<>2 then raise exception 'Correction did not update both marks';end if;
 if exists(select from public.school_exams where id=p and (results_published_at is distinct from stamp or schedule_published_at is distinct from schedule or not published))
 then raise exception 'Exam publication lifecycle changed';end if;
 select id into legacy from public.school_exams where group_id is null and published and name='Late-marked exam';
 begin
  update public.school_exams set published=false where id=legacy;raise exception 'Legacy paper could be unpublished to bypass correction';
 exception when object_not_in_prerequisite_state then null;end;
 begin
  update public.school_exam_results set score_percent=100 where exam_id=p;raise exception 'Direct update bypass';
 exception when object_not_in_prerequisite_state then null;end;
 perform set_config('qa.role','student',false);
 if (select score_percent from public.schools_exam_paper_marks(t,p))<>76.25 then raise exception 'Pupil did not see approved mark';end if;
end $$;
reset role;

do $$
begin
 if (select count(*) from schools_private.exam_correction_audit where action='exam.result_correction_submitted')<>2
 or (select count(*) from schools_private.exam_correction_audit where action='exam.result_correction_approved')<>1
 or (select count(*) from schools_private.exam_correction_audit where action='exam.result_correction_returned')<>1
 then raise exception 'A result correction decision was not audited';end if;
 if (select count(*) from schools_private.exam_result_corrections where state in ('approved','returned') and reason='Paper was rechecked' and jsonb_array_length(changes)=2 and decided_by is not null)<>2
 then raise exception 'Reason or before/after snapshot was not retained';end if;
end $$;
