begin;
insert into auth.users(id,email,email_confirmed_at) values
('00000000-0000-0000-0000-000000000011','hr@example.test',now()),('00000000-0000-0000-0000-000000000013','teacher@example.test',now()),('00000000-0000-0000-0000-000000000015','elsewhere@example.test',now()),
('00000000-0000-0000-0000-000000000016','new@example.test',now()),
('00000000-0000-0000-0000-000000000017','learner@example.test',now()),
('00000000-0000-0000-0000-000000000018','disabled@example.test',now()),
('00000000-0000-0000-0000-000000000019','unverified@example.test',null);
insert into public.schools(id,name,slug,status) values
('00000000-0000-0000-0000-000000000001','First','first','active'),('00000000-0000-0000-0000-000000000002','Second','second','active');
insert into public.school_memberships(school_id,user_id,role,active) values
('00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000011','hr_manager',true),
('00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000013','teacher',true),
('00000000-0000-0000-0000-000000000002','00000000-0000-0000-0000-000000000015','teacher',true),
('00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000016','teacher',true),
('00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000017','student',true),
('00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000018','teacher',true),
('00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000019','teacher',true);
insert into schools_private.teacher_panel_preferences(school_id,teacher_user_id,panels) values
('00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000018',array[]::text[]);
insert into public.school_staff_directory(school_id,user_id,staff_role,display_name) values
('00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000013','teacher','First Employee'),
('00000000-0000-0000-0000-000000000002','00000000-0000-0000-0000-000000000015','teacher','Foreign Employee');
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000011',true);
do $$
declare t uuid:='00000000-0000-0000-0000-000000000001'; employee text:='00000000-0000-0000-0000-000000000013';
 a jsonb:=jsonb_build_object('staff','teacher@example.test','start','2025-01-01T10:00:00.000Z','end','2025-01-01T15:00:00.000Z');
 f jsonb:=jsonb_build_object('staff','Column 1','start','Column 2','end','Column 3','delimiter','comma'); r jsonb;
begin
 if public.schools_staff_time_import_format(t,f)<>f or public.schools_staff_time_import_format(t)<>f then raise exception 'Mapping not persisted';end if;
 r:=public.schools_import_staff_time(t,jsonb_build_array(a,a,a||'{"staff":"elsewhere@example.test"}'::jsonb,a||'{"start":"2025-01-01T12:00:00.000Z"}'::jsonb));
 if r->0->>'status' is distinct from 'ready' or r->0->>'employee' is distinct from employee or r->1->>'status' is distinct from 'duplicate'
  or r->2->>'status' is distinct from 'unmatched' or r->3->>'status' is distinct from 'overlap' then raise exception 'Bad preview: %',r;end if;
 if exists(select from public.school_staff_time_entries) then raise exception 'Preview wrote time';end if;
 r:=public.schools_import_staff_time(t,jsonb_build_array(a),true);
 if r->0->>'status' is distinct from 'changed' then raise exception 'Import ignored expected employee';end if;
 a:=a||jsonb_build_object('employee',employee);
 r:=public.schools_import_staff_time(t,jsonb_build_array(a),true);
 if r->0->>'status' is distinct from 'imported' then raise exception 'Import failed: %',r;end if;
 r:=public.schools_import_staff_time(t,jsonb_build_array(a),true);
 if r->0->>'status' is distinct from 'duplicate' or (select count(*) from public.school_staff_time_entries)<>1 then raise exception 'Retry duplicated record';end if;
 perform set_config('request.jwt.claim.sub',employee,true);
 begin perform public.schools_import_staff_time(t,jsonb_build_array(a),true);raise exception 'Teacher could import';exception when insufficient_privilege then null;end;
end $$;
do $$
declare t uuid:='00000000-0000-0000-0000-000000000001'; actor text; req uuid:=gen_random_uuid(); e uuid;
begin
 perform set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000016',true);
 e:=public.schools_staff_clock_in(t,req);
 if e is distinct from public.schools_staff_clock_in(t,req) then raise exception 'Clock retry changed';end if;
 if e is distinct from public.schools_staff_clock_out(t,e,gen_random_uuid()) then raise exception 'New staff cannot clock out';end if;
 foreach actor in array array['00000000-0000-0000-0000-000000000017','00000000-0000-0000-0000-000000000018','00000000-0000-0000-0000-000000000019']
 loop
  perform set_config('request.jwt.claim.sub',actor,true);
  begin perform public.schools_staff_clock_in(t,gen_random_uuid());raise exception 'Ineligible user clocked in';
  exception when insufficient_privilege then null;end;
 end loop;
end $$;
reset role;
do $$begin if (select count(*) from schools_private.audit_log where action='staff_time.csv_imported')<>1 then raise exception 'Missing audit';end if;end$$;
rollback;
