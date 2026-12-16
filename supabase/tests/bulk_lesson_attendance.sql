do $$
declare t uuid:=gen_random_uuid(); c uuid:=gen_random_uuid(); s uuid:=gen_random_uuid(); u uuid:=gen_random_uuid(); l uuid:=gen_random_uuid(); future uuid:=gen_random_uuid();
 a uuid:='00000000-0000-4000-8000-000000000011'; b uuid:='00000000-0000-4000-8000-000000000022'; locked uuid:='00000000-0000-4000-8000-000000000033';
 wc timestamptz:=clock_timestamp(); good jsonb; bad jsonb; result jsonb;
begin
 insert into auth.users values(u);
 insert into public.school_classes values(t,c,gen_random_uuid(),'Fixture','2026');
 insert into public.school_teacher_subjects values(t,c,s,u);
 insert into public.school_students values(t,a,c,'A','1',null),(t,b,c,'B','2',null),(t,locked,c,'C','3',null);
 insert into public.school_lessons values(t,l,c,u,s,wc-interval '5 minutes',wc+interval '5 minutes'),(t,future,c,u,s,wc+interval '20 minutes',wc+interval '30 minutes');
 insert into schools_private.student_leave(school_id,student_id,requested_by,leave_day,starts_at,ends_at,reason,status,reviewed_at)
 values(t,locked,u,(wc at time zone 'Asia/Karachi')::date,wc-interval '6 minutes',wc+interval '1 hour','Fixture leave','approved',wc-interval '6 minutes');
 perform set_config('qa.school',t::text,true);perform set_config('qa.subject',s::text,true);perform set_config('qa.user',u::text,true);perform set_config('qa.mode','teacher',true);
 good:=jsonb_build_array(jsonb_build_object('student_id',a,'status','present'),jsonb_build_object('student_id',b,'status','late'));
 bad:=good||jsonb_build_array(jsonb_build_object('student_id',locked,'status','absent'));
 set local role authenticated;
 begin perform public.schools_mark_lesson_attendance_bulk(t,l,bad);raise exception 'Locked pupil allowed';exception when sqlstate 'P0018' then null;end;
 result:=public.schools_attendance_lesson_workspace(t,l);
 if result->'summary'->>'unmarked' is distinct from '2' then raise exception 'Batch was partially written: %',result;end if;
 begin perform public.schools_mark_lesson_attendance_bulk(t,l,good||good);raise exception 'Duplicate pupil allowed';exception when invalid_parameter_value then null;end;
 begin perform public.schools_mark_lesson_attendance_bulk(t,future,good);raise exception 'Future lesson allowed';exception when sqlstate 'P0019' then null;end;
 result:=public.schools_mark_lesson_attendance_bulk(t,l,good);
 if result->>'saved_count' is distinct from '2' then raise exception 'Batch save failed: %',result;end if;
 result:=public.schools_attendance_lesson_workspace(t,l);
 if result->'summary'->>'present' is distinct from '1' or result->'summary'->>'late' is distinct from '1'
  or result->'summary'->>'excused' is distinct from '1' or result->'publication'->>'can_publish' is distinct from 'true' then
  raise exception 'Roster or publication wrong: %',result;end if;
 perform public.schools_publish_lesson_attendance(t,l);
 begin perform public.schools_mark_lesson_attendance_bulk(t,l,good);raise exception 'Published register changed';exception when sqlstate 'P0020' then null;end;
 perform set_config('qa.mode','owner',true);
 begin perform public.schools_mark_lesson_attendance_bulk(t,l,good);raise exception 'Unassigned owner marked';exception when insufficient_privilege then null;end;
end $$;
