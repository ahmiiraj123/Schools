begin;
do $$
declare t uuid:=gen_random_uuid(); br uuid:=gen_random_uuid(); c uuid:=gen_random_uuid();
 student uuid:=gen_random_uuid(); pupil uuid:=gen_random_uuid(); owner_id uuid:=gen_random_uuid();
 zone text; day_local date; result jsonb; leave_id uuid; old_id uuid; a record;
begin
 insert into auth.users(id) values(student),(owner_id);
 insert into public.schools(id,name,slug,status) values(t,'Synthetic leave', 'synthetic-leave', 'active');
 insert into public.school_branches(school_id,id,name) values(t,br,'Synthetic branch');
 insert into public.school_classes(school_id,id,branch_id,name,academic_year) values(t,c,br,'Synthetic class','2099');
 insert into public.school_memberships(school_id,user_id,role,active) values(t,student,'student',true),(t,owner_id,'owner',true);
 insert into public.school_students(school_id,id,class_id,student_number,display_name,user_id)
 values(t,pupil,c,'SL-RANGE','Synthetic learner',student);
 zone:=schools_private.planning_zone(t);day_local:=(statement_timestamp() at time zone zone)::date;
 perform set_config('request.jwt.claim.sub',student::text,true);
 result:=public.schools_request_student_leave_range(t,day_local,day_local+2,'12:00','Synthetic test');
 leave_id:=(result->>'id')::uuid;
 if result->>'status'<>'pending' or result->>'ends_on'<>(day_local+2)::text then raise exception 'Range was not saved';end if;
 if schools_private.student_leave_covers(t,pupil,(day_local+1)::timestamp at time zone zone) then raise exception 'Pending leave changed attendance';end if;
 begin
  perform public.schools_request_student_leave(t,day_local+1,null,'Overlap via legacy RPC');
  raise exception 'Legacy endpoint allowed overlap';
 exception when unique_violation then null;end;
 begin
  perform public.schools_request_student_leave_range(t,day_local+4,day_local+3,null,'Reversed');
  raise exception 'Reversed range accepted';
 exception when invalid_parameter_value then null;end;
 begin
  perform public.schools_request_student_leave_range(t,day_local+3,day_local+4,'12:00','Future cutoff');
  raise exception 'Future cutoff accepted';
 exception when invalid_parameter_value then null;end;
 if (public.schools_student_leave_workspace(t,br)->'requests'->0->>'ends_on')<>(day_local+2)::text then raise exception 'Student workspace omitted range';end if;
 old_id:=(public.schools_request_student_leave(t,day_local+3,null,'Next date')->>'id')::uuid;
 if old_id is null then raise exception 'Adjacent single date refused';end if;
 perform set_config('request.jwt.claim.sub',owner_id::text,true);
 if not exists(select from jsonb_array_elements(public.schools_student_leave_workspace(t,br)->'requests') r where r->>'id'=leave_id::text and r->>'ends_on'=(day_local+2)::text) then raise exception 'Reviewer cannot see range';end if;
 begin
  perform public.schools_request_student_leave_range(t,day_local+5,day_local+6,null,'Wrong role');
  raise exception 'Owner acted as student';
 exception when insufficient_privilege then null;end;
 perform public.schools_review_student_leave(t,leave_id,'approved');
 select * into a from schools_private.student_leave where id=leave_id;
 if schools_private.student_leave_covers(t,pupil,(day_local+time '11:59') at time zone zone)
  or not schools_private.student_leave_covers(t,pupil,(day_local+1)::timestamp at time zone zone)
  or not schools_private.student_leave_covers(t,pupil,(day_local+2+time '23:59') at time zone zone)
  or schools_private.student_leave_covers(t,pupil,(day_local+3)::timestamp at time zone zone)
  or schools_private.register_leave_covers(t,pupil,(day_local+1)::timestamp at time zone zone,a.reviewed_at-interval '1 second') then
   raise exception 'Range attendance bounds or sealed attendance changed';end if;
end $$;
rollback;
