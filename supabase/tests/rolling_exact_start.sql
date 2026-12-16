-- Run in a disposable database after the migrations, with the worker test fixture available.
do $$
declare
 t uuid:='10000000-0000-4000-8000-000000000001';
 b uuid:=gen_random_uuid(); other uuid:=gen_random_uuid(); c uuid:=gen_random_uuid(); c_other uuid:=gen_random_uuid();
 s uuid:=gen_random_uuid(); teach uuid:=gen_random_uuid();
 first_date date:=(date_trunc('month',now())+interval '2 months - 1 day')::date;
 next_date date:=first_date+1;
 q jsonb; draft jsonb; readback jsonb; result jsonb; n int;
begin
 insert into public.school_branches values(t,b,'Barnala'),(t,other,'Other');
 insert into public.school_classes(school_id,id,branch_id,name) values(t,c,b,'Grade 8 A'),(t,c_other,other,'Grade 7');
 insert into public.school_subjects values(t,s,'Mathematics');
 insert into public.school_class_subjects values(t,c,s);
 insert into public.school_staff_directory values(t,teach,'Maths teacher');
 insert into public.school_memberships values(t,teach,'teacher',true);
 insert into public.school_timetable_rooms(school_id,branch_id,room_key,label,available) values(t,b,'room 1','Room 1',true);
 insert into public.school_timetable_plans values(t,b,jsonb_build_object('days','[1,2,3,4,5,6,7]'::jsonb,'start','09:00','end','13:00','minutes',45,
  'break_start','11:00','break_end','11:30','requirements',jsonb_build_array(jsonb_build_object('class_id',c,'subject_id',s,'periods',7))),1);
 q:=schools_private.preview_timetable_period(t,b,'rolling',first_date);
 if jsonb_array_length(q->'pattern')<>0 or q->'missing'->0->>'reason'<>'No eligible active teacher' then raise exception 'Missing teacher was not reported'; end if;
 insert into public.school_teacher_subjects values(t,c,teach,s);
 q:=schools_private.preview_timetable_period(t,b,'rolling',first_date);
 if jsonb_array_length(q->'pattern')<>7 or jsonb_array_length(q->'slots')<>1 or
    (q->'slots'->0->>'begins_at')::timestamptz::date<>first_date then raise exception 'Month-end preview: %',q;end if;
 insert into public.school_lessons(school_id,class_id,subject_id,teacher_user_id,room,begins_at,ends_at)
 values(t,c_other,s,teach,'room 1',(q->'slots'->0->>'begins_at')::timestamptz,(q->'slots'->0->>'ends_at')::timestamptz);
 result:=schools_private.preview_timetable_period(t,b,'rolling',first_date);
 if jsonb_array_length(result->'slots')<>0 or result->'missing'->0->>'reason' is distinct from 'Class, teacher or room conflict' then
  raise exception 'Cross-branch teacher overlap was not detected';end if;
 delete from public.school_lessons where class_id=c_other;
 if q->'pattern'->0->>'class_name'<>'Grade 8 A' or q->'pattern'->0->>'subject_name'<>'Mathematics' or q->'pattern'->0->>'teacher_name'<>'Maths teacher' then raise exception 'Unlabelled pattern';end if;
 perform schools_private.insert_period_plan(t,q->'slots');
 select count(*) into n from public.school_lessons;
 draft:=schools_private.timetable_draft_checkout(t,b,'generate',0,jsonb_build_object('mode','rolling','start',first_date));
 if jsonb_array_length(draft->'draft'->'slots')<>0 or (draft->'draft'->>'already')::int<>1 then raise exception 'Existing period was duplicated';end if;
 update public.school_timetable_drafts d set body=jsonb_set(d.body,'{pattern}',(select jsonb_agg(p-'class_name'-'subject_name'-'teacher_name') from jsonb_array_elements(d.body->'pattern') p));
 readback:=schools_private.timetable_draft_checkout(t,b,'read');
 if readback->'draft'->'pattern'->0->>'subject_name' is distinct from 'Mathematics' then raise exception 'Legacy draft names not recovered';end if;
 begin
  perform schools_private.timetable_draft_checkout(t,b,'publish',1,jsonb_build_object('draft_id',draft->>'draft_id'));
  raise exception 'Inactive worker permitted publication';
 exception when sqlstate 'P0006' then null;end;
 insert into cron.job values('schools-extend-rolling-timetables',true);
 result:=schools_private.timetable_draft_checkout(t,b,'publish',1,jsonb_build_object('draft_id',draft->>'draft_id'));
 if result->>'rolling'<>'true' or (result->>'published')::int<>0 or (select count(*) from public.school_lessons)<>n then raise exception 'Activation should preserve the existing period: %',result;end if;
 if not exists(select from public.school_rolling_timetables r where r.active and r.starts_on=first_date and r.next_month=next_date) then raise exception 'Misaligned next month';end if;
 q:=schools_private.repeat_timetable_month(t,b,next_date,(select pattern from public.school_rolling_timetables where branch_id=b));
 if jsonb_array_length(q->'slots')<>((next_date+interval '1 month')::date-next_date) then raise exception 'Next month not covered';end if;
 update public.school_timetable_rooms set available=false where branch_id=b;
 q:=schools_private.repeat_timetable_month(t,b,next_date,(select pattern from public.school_rolling_timetables where branch_id=b));
 if q->'missing'->0->>'reason' is distinct from 'Room unavailable' then raise exception 'Unavailable room used';end if;
 update public.school_timetable_rooms set available=true where branch_id=b;
 delete from public.school_teacher_subjects where class_id=c and subject_id=s;
 q:=schools_private.repeat_timetable_month(t,b,next_date,(select pattern from public.school_rolling_timetables where branch_id=b));
 if q->'missing'->0->>'reason' is distinct from 'Teacher is no longer eligible' or jsonb_array_length(q->'slots')<>0 then raise exception 'Unlinked teacher still eligible';end if;
 perform schools_private.rolling_timetable_control(t,b,true);
 if (select active from public.school_rolling_timetables where branch_id=b) or (select count(*) from public.school_lessons)<>n then raise exception 'Stopping changed history';end if;
end $$;
