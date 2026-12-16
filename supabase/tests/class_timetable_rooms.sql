begin;
do $$
declare t uuid:='10000000-0000-4000-8000-000000000001'; b1 uuid:=gen_random_uuid(); b2 uuid:=gen_random_uuid();
 c1 uuid:=gen_random_uuid();c2 uuid:=gen_random_uuid(); sub uuid:=gen_random_uuid();teacher uuid:=gen_random_uuid();
 pupil_user uuid:='20000000-0000-4000-8000-000000000001'; future timestamptz:=now()+interval '1 hour';
 created uuid;v jsonb;
begin
 perform set_config('qa.role','owner',true);perform set_config('qa.uid',pupil_user::text,true);
 insert into public.school_branches values(t,b1,'Branch 1'),(t,b2,'Branch 2');
 insert into public.school_classes(school_id,id,branch_id,name,room_number,academic_year) values(t,c1,b1,'Grade 8 A','801','2099'),(t,c2,b2,'Grade 8 B','999','2099');
 insert into public.school_students values(t,gen_random_uuid(),c1,pupil_user);
 insert into public.school_subjects values(t,sub,'Maths');
 insert into public.school_rolling_timetables(school_id,branch_id,active) values(t,b1,true),(t,b2,true);
 insert into public.school_lessons values
  (gen_random_uuid(),t,b1,c1,sub,teacher,'lab 2',future,future+interval '1 hour'),
  (gen_random_uuid(),t,b1,c1,sub,teacher,'room 4',future+interval '2 hours',future+interval '3 hours'),
  (gen_random_uuid(),t,b2,c2,sub,teacher,'restricted',future,future+interval '1 hour');
 execute 'set local role authenticated';
 created:=public.schools_save_class_details(t,b1,'New class');
 perform public.schools_save_class_details(t,b1,'Renamed class',c1);
 if (select room_number from public.school_classes where id=c1)<>'801'
  or (select room_number from public.school_classes where id=created) is not null then
   raise exception 'New form wrongly changed the legacy room';
 end if;
 v:=public.schools_class_timetable_periods(t,c1);
 if jsonb_array_length(v)<>2 or v->0->>'room'<>'lab 2' or v->1->>'room'<>'room 4' or v->0->>'subject_id'<>sub::text then
  raise exception 'Wrong published class periods: %', v;
 end if;
 perform set_config('qa.role','student',true);
 if public.schools_class_timetable_periods(t,c2)<>'[]' then raise exception 'Other class visible to student';end if;
 if jsonb_array_length(public.schools_class_timetable_periods(t,c1))<>2 then raise exception 'Own rooms not visible';end if;
 begin
  perform public.schools_save_class_details(t,b1,'Unauthorized',c1);
  raise exception 'Student edited the class';
 exception when insufficient_privilege then null;end;
 execute 'reset role';
 update public.school_rolling_timetables set active=false where school_id=t and branch_id=b1;
 if public.schools_class_timetable_periods(t,c1)<>'[]' then raise exception 'Inactive timetable still surfaced';end if;
end $$;
rollback;
