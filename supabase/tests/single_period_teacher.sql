do $$
declare t uuid:=gen_random_uuid(); b uuid:=gen_random_uuid(); c uuid:=gen_random_uuid(); s uuid:=gen_random_uuid();
 manager uuid:=gen_random_uuid(); regular uuid:=gen_random_uuid(); cover uuid:=gen_random_uuid(); student uuid:=gen_random_uuid();
 l uuid:=gen_random_uuid(); other_l uuid:=gen_random_uuid(); future_l uuid:=gen_random_uuid(); makeup uuid; leave_id uuid;
 now_at timestamptz:=clock_timestamp(); d date:=(clock_timestamp() at time zone 'Asia/Karachi')::date; result jsonb;
begin
 insert into auth.users values(manager),(regular),(cover),(student);
 insert into public.school_memberships values(t,manager,'owner',true),(t,regular,'teacher',true),(t,cover,'teacher',true),(t,student,'student',true);
 insert into public.school_staff_directory values(t,regular,'Teacher One'),(t,cover,'Teacher Two');
 insert into public.school_branches values(t,b,'Fixture branch');
 insert into public.school_classes values(t,c,b,'Fixture class','2026');
 insert into public.school_subjects values(t,s,'Maths');
 insert into public.school_class_subjects values(t,c,s);
 insert into public.school_teacher_subjects values(t,c,s,regular);
 insert into public.school_students values(t,student,c,'Fixture pupil','1',student);
 insert into public.school_timetable_rooms values(t,b,'room 1','Room 1',true);
 insert into public.school_lessons(school_id,id,class_id,teacher_user_id,subject_id,begins_at,ends_at,room) values
 (t,l,c,regular,s,now_at-interval '2 minutes',now_at+interval '10 minutes','room 1'),
 (t,other_l,c,regular,s,now_at+interval '1 hour',now_at+interval '2 hours','room 1'),
 (t,future_l,c,regular,s,(d+2+time '10:00') at time zone 'Asia/Karachi',(d+2+time '11:00') at time zone 'Asia/Karachi','room 1');
 perform set_config('qa.school',t::text,true);perform set_config('qa.subject',s::text,true);perform set_config('qa.user',manager::text,true);perform set_config('qa.mode','owner',true);
 set local role authenticated;
 begin perform public.schools_save_period_teacher(t,future_l,cover,p_expected_teacher=>regular);raise exception 'Future cover without approved leave';exception when invalid_parameter_value then null;end;
 if public.schools_save_period_teacher(t,l,cover,p_expected_teacher=>regular) is distinct from l then raise exception 'Substitute not assigned';end if;
 result:=public.schools_period_cover_options(t,b);
 if not exists(select from jsonb_array_elements(result->'periods') x where x->>'id'=l::text and x->>'teacher_user_id'=cover::text) then raise exception 'Manager view missing cover';end if;
 makeup:=public.schools_save_period_teacher(t,null,cover,b,c,s,now_at+interval '4 hours',45,'room 1');
 if makeup is null then raise exception 'Make-up lesson not created';end if;
 perform set_config('qa.user',cover::text,true);perform set_config('qa.mode','teacher',true);
 result:=public.schools_attendance_lesson_workspace(t,l);
 if result->'publication'->>'can_mark' is distinct from 'true' then raise exception 'Cover attendance unavailable';end if;
 begin perform public.schools_attendance_lesson_workspace(t,other_l);raise exception 'Cover teacher can see unrelated period';exception when insufficient_privilege then null;end;
 perform public.schools_mark_lesson_attendance(t,l,student,'present');
 perform public.schools_publish_lesson_attendance(t,l);
 result:=public.schools_my_period_cover(t,b);
 if not exists(select from jsonb_array_elements(result->'periods') x where x->>'kind'='makeup') then raise exception 'Cover timetable missing makeup';end if;
 perform set_config('qa.user',regular::text,true);
 begin perform public.schools_attendance_lesson_workspace(t,l);raise exception 'Original teacher still sees covered register';exception when insufficient_privilege then null;end;
 reset role;
 insert into public.school_leave_requests(school_id,employee_id,starts_on,ends_on,category) values(t,regular,d+2,d+2,'annual') returning id into leave_id;
 insert into public.school_leave_decisions(school_id,request_id,decision) values(t,leave_id,'approved');
 perform set_config('qa.user',manager::text,true);perform set_config('qa.mode','owner',true);
 set local role authenticated;
 result:=public.schools_period_cover_options(t,b);
 if not exists(select from jsonb_array_elements(result->'periods') x where x->>'id'=future_l::text and x->>'future_leave'='true') then raise exception 'Approved future leave period missing';end if;
 if public.schools_save_period_teacher(t,future_l,cover,p_expected_teacher=>regular) is distinct from future_l then raise exception 'Approved future cover failed';end if;
 reset role;
 if not exists(select from public.school_teacher_subjects where school_id=t and class_id=c and subject_id=s and teacher_user_id=regular)
 or exists(select from public.school_teacher_subjects where school_id=t and teacher_user_id=cover) then raise exception 'Permanent link changed';end if;
end $$;
