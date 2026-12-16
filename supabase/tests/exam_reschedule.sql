set role authenticated;
select set_config('qa.role','owner',false);
do $$
declare t constant uuid:='10000000-0000-4000-8000-000000000001'; b constant uuid:='40000000-0000-4000-8000-000000000001';
 other_school constant uuid:='10000000-0000-4000-8000-000000000002'; other_branch constant uuid:='40000000-0000-4000-8000-000000000002';
 child constant uuid:='30000000-0000-4000-8000-000000000001';
 g uuid; paper uuid; sibling uuid; legacy uuid; original timestamptz; sibling_date timestamptz; announcement timestamptz; desired timestamptz; feed jsonb;
begin
 select id into g from public.school_exam_groups where name='Midterm';
 select id,scheduled_at,schedule_published_at into paper,original,announcement from public.school_exams where group_id=g and not published;
 select id,scheduled_at into sibling,sibling_date from public.school_exams where group_id=g and published;
 select id into legacy from public.school_exams where group_id is null and name='Late-marked exam';
 desired:=original+interval '4 hours';
 if paper is null or sibling is null or legacy is null or announcement is null then raise exception 'Missing exam fixture';end if;
 perform set_config('qa.role','teacher',false);
 begin
  perform public.schools_reschedule_exam_paper(t,b,paper,original,desired);raise exception 'Teacher changed schedule';
 exception when insufficient_privilege then null;end;
 perform set_config('qa.role','administrator',false);
 begin
  perform public.schools_reschedule_exam_paper(other_school,null,paper,original,desired);raise exception 'Foreign school schedule changed';
 exception when insufficient_privilege then null;end;
 begin
  perform public.schools_reschedule_exam_paper(t,other_branch,paper,original,desired);raise exception 'Foreign branch schedule changed';
 exception when insufficient_privilege then null;end;
 begin
  perform public.schools_reschedule_exam_paper(t,b,paper,original,'infinity');raise exception 'Invalid schedule accepted';
 exception when invalid_parameter_value then null;end;
 if public.schools_reschedule_exam_paper(t,b,paper,original,desired) is distinct from true then raise exception 'Updated date not confirmed';end if;
 if public.schools_reschedule_exam_paper(t,b,paper,original,desired) is distinct from true then raise exception 'Same requested date not idempotent';end if;
 begin
  perform public.schools_reschedule_exam_paper(t,b,paper,original,desired+interval '1 hour');raise exception 'Stale overwrite was accepted';
 exception when serialization_failure then null;end;
 if not exists(select from public.school_exams where id=paper and scheduled_at=desired and schedule_published_at=announcement and not published)
  or not exists(select from public.school_exams where id=sibling and scheduled_at=sibling_date and published)
 then raise exception 'Paper schedule publication or sibling exam was altered';end if;
 if exists(select from public.school_exam_results where exam_id=paper) then raise exception 'Marks changed';end if;
 perform set_config('qa.role','student',false);
 feed:=public.schools_exam_feed(t,b,'upcoming');
 if not exists(select from jsonb_array_elements(feed) f cross join lateral jsonb_array_elements(f->'papers') p
   where p->>'id'=paper::text and (p->>'scheduled_at')::timestamptz=desired) then raise exception 'Updated announced date not immediately student-visible';end if;
 perform set_config('qa.role','owner',false);
 begin
  perform public.schools_reschedule_exam_paper(t,b,sibling,sibling_date,sibling_date+interval '1 hour');raise exception 'Published schedule not locked';
 exception when object_not_in_prerequisite_state then null;end;
 begin
  update public.school_exams set scheduled_at=scheduled_at+interval '1 hour' where id=sibling;raise exception 'Direct write bypassed grouped date lock';
 exception when object_not_in_prerequisite_state then null;end;
 begin
  update public.school_exams set scheduled_at=scheduled_at+interval '1 hour' where id=legacy;raise exception 'Direct write bypassed legacy date lock';
 exception when object_not_in_prerequisite_state then null;end;
 if not exists(select from public.school_exam_results where exam_id=sibling and student_id=child and score_percent=76.25) then raise exception 'Published marks changed';end if;
end $$;
reset role;
