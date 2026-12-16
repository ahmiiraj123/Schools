\set ON_ERROR_STOP on
begin;
insert into auth.users(id,email) values
('bc9e3e43-63cf-4d73-9c41-8a2a6a92b110','pupil-qa-owner@example.invalid'),
('bc9e3e43-63cf-4d73-9c41-8a2a6a92b111','pupil-qa-student-a@example.invalid'),
('bc9e3e43-63cf-4d73-9c41-8a2a6a92b112','pupil-qa-student-b@example.invalid');
insert into public.schools(id,name,slug,status) values
('bc9e3e43-63cf-4d73-9c41-8a2a6a92b120','Pupil fixture A','pupil-fixture-a','active'),
('bc9e3e43-63cf-4d73-9c41-8a2a6a92b121','Pupil fixture B','pupil-fixture-b','active');
insert into public.school_branches(school_id,id,name) values
('bc9e3e43-63cf-4d73-9c41-8a2a6a92b120','bc9e3e43-63cf-4d73-9c41-8a2a6a92b130','Fixture branch A'),
('bc9e3e43-63cf-4d73-9c41-8a2a6a92b121','bc9e3e43-63cf-4d73-9c41-8a2a6a92b131','Fixture branch B');
insert into public.school_classes(school_id,id,branch_id,name,academic_year) values
('bc9e3e43-63cf-4d73-9c41-8a2a6a92b120','bc9e3e43-63cf-4d73-9c41-8a2a6a92b140','bc9e3e43-63cf-4d73-9c41-8a2a6a92b130','Fixture class A','2026/27'),
('bc9e3e43-63cf-4d73-9c41-8a2a6a92b121','bc9e3e43-63cf-4d73-9c41-8a2a6a92b141','bc9e3e43-63cf-4d73-9c41-8a2a6a92b131','Fixture class B','2026/27');
insert into public.school_admissions(school_id,id,branch_id,applicant_name,stage) values
('bc9e3e43-63cf-4d73-9c41-8a2a6a92b120','bc9e3e43-63cf-4d73-9c41-8a2a6a92b160','bc9e3e43-63cf-4d73-9c41-8a2a6a92b130','Approved fixture','approved'),
('bc9e3e43-63cf-4d73-9c41-8a2a6a92b121','bc9e3e43-63cf-4d73-9c41-8a2a6a92b161','bc9e3e43-63cf-4d73-9c41-8a2a6a92b131','Wrong school fixture','approved');
insert into public.school_memberships(school_id,user_id,role,active) values
('bc9e3e43-63cf-4d73-9c41-8a2a6a92b120','bc9e3e43-63cf-4d73-9c41-8a2a6a92b110','owner',true),
('bc9e3e43-63cf-4d73-9c41-8a2a6a92b120','bc9e3e43-63cf-4d73-9c41-8a2a6a92b111','student',true),
('bc9e3e43-63cf-4d73-9c41-8a2a6a92b120','bc9e3e43-63cf-4d73-9c41-8a2a6a92b112','student',true);
insert into schools_private.subscription_plans(id,name,status,billing_interval,currency,price_minor,features)
 values('bc9e3e43-63cf-4d73-9c41-8a2a6a92b150','Pupil fixture plan','active','monthly','GBP',0,array[]::text[]);
insert into public.school_plan_assignments(school_id,plan_id,plan_name,billing_interval,currency,price_minor,features,starts_on,ends_on,trial)
 select s,'bc9e3e43-63cf-4d73-9c41-8a2a6a92b150','Pupil fixture plan','monthly','GBP',0,array[]::text[],current_date-1,current_date+30,false
 from unnest(array['bc9e3e43-63cf-4d73-9c41-8a2a6a92b120'::uuid,'bc9e3e43-63cf-4d73-9c41-8a2a6a92b121'::uuid]) s;
do $$
declare s uuid='bc9e3e43-63cf-4d73-9c41-8a2a6a92b120'; other_s uuid='bc9e3e43-63cf-4d73-9c41-8a2a6a92b121';
 c uuid='bc9e3e43-63cf-4d73-9c41-8a2a6a92b140'; other_c uuid='bc9e3e43-63cf-4d73-9c41-8a2a6a92b141';
 owner_jwt text='{"sub":"bc9e3e43-63cf-4d73-9c41-8a2a6a92b110","role":"authenticated","aal":"aal2"}';
 student_a text='{"sub":"bc9e3e43-63cf-4d73-9c41-8a2a6a92b111","role":"authenticated","aal":"aal1"}';
 student_b text='{"sub":"bc9e3e43-63cf-4d73-9c41-8a2a6a92b112","role":"authenticated","aal":"aal1"}';
 pupil_a uuid; pupil_b uuid; req uuid; conversion jsonb; x jsonb; y jsonb; rev text;
begin
 execute 'set local role authenticated';
 perform set_config('request.jwt.claims',owner_jwt,true);
 conversion:=public.schools_enrol_student(s,c,'Converted fixture','bc9e3e43-63cf-4d73-9c41-8a2a6a92b160');
 if conversion->>'student_number' not like 'ST-%' or (select stage from public.school_admissions where school_id=s and id='bc9e3e43-63cf-4d73-9c41-8a2a6a92b160') is distinct from 'enrolled' then raise exception 'Approved applicant did not convert'; end if;
 begin perform public.schools_enrol_student(s,c,'Duplicate conversion','bc9e3e43-63cf-4d73-9c41-8a2a6a92b160'); raise exception 'Duplicate conversion allowed'; exception when raise_exception then if sqlerrm<>'Approved admission in class branch required' then raise; end if; end;
 begin perform public.schools_enrol_student(s,c,'Cross-tenant conversion','bc9e3e43-63cf-4d73-9c41-8a2a6a92b161'); raise exception 'Cross-tenant conversion allowed'; exception when raise_exception then if sqlerrm<>'Approved admission in class branch required' then raise; end if; end;
 x:=public.schools_enrol_student(s,c,'Pupil A'); y:=public.schools_enrol_student(s,c,'Pupil B');
 pupil_a:=(x->>'id')::uuid; pupil_b:=(y->>'id')::uuid;
 if pupil_a is null or pupil_b is null or pupil_a=pupil_b or x->>'student_number' not like 'ST-%' or x->>'student_number'=y->>'student_number' then raise exception 'Generated student identities failed'; end if;
 begin perform public.schools_enrol_student(s,other_c,'Wrong class'); raise exception 'Cross-school class allowed'; exception when invalid_parameter_value then null; end;
 begin perform public.schools_student_profile(other_s,pupil_a); raise exception 'Cross-school viewer allowed'; exception when insufficient_privilege then null; end;
 execute 'reset role';
 if exists(select 1 from public.school_students where school_id=s and user_id is not null) then raise exception 'Enrollment implicitly linked login'; end if;
 update public.school_students set user_id='bc9e3e43-63cf-4d73-9c41-8a2a6a92b111' where school_id=s and id=pupil_a;
 update public.school_students set user_id='bc9e3e43-63cf-4d73-9c41-8a2a6a92b112' where school_id=s and id=pupil_b;
 execute 'set local role authenticated';
 perform set_config('request.jwt.claims',student_a,true);
 x:=public.schools_student_profile(s); rev:=x->>'revision';
 if x->>'id' is distinct from pupil_a::text then raise exception 'Own account-link lookup failed'; end if;
 begin perform public.schools_student_profile(s,pupil_b); raise exception 'Student read another pupil'; exception when insufficient_privilege then null; end;
 begin perform public.schools_update_student_profile(s,pupil_a,rev,'{"preferred_name":"Forbidden"}'); raise exception 'Student wrote official details'; exception when insufficient_privilege then null; end;
 begin perform public.schools_request_student_profile_change(s,pupil_a,rev,'{"class_id":"no"}'); raise exception 'Student changed forbidden field'; exception when invalid_parameter_value then null; end;
 req:=(public.schools_request_student_profile_change(s,pupil_a,rev,'{"preferred_name":"Proposed","contact_email":"pupil-a@example.invalid"}')->>'id')::uuid;
 x:=public.schools_student_profile(s);
 if x->>'preferred_name' is not null or x->'pending_request'->>'id' is distinct from req::text then raise exception 'Pending changed official profile'; end if;
 perform set_config('request.jwt.claims',student_b,true);
 begin perform public.schools_student_profile_requests(s); raise exception 'Student read review queue'; exception when insufficient_privilege then null; end;
 begin perform public.schools_request_student_profile_change(s,pupil_a,rev,'{"preferred_name":"Other"}'); raise exception 'Student requested change for other pupil'; exception when insufficient_privilege then null; end;
 perform set_config('request.jwt.claims',owner_jwt,true);
 y:=public.schools_student_profile_requests(s);
 if y->0->>'id' is distinct from req::text then raise exception 'Request not in correct review queue'; end if;
 perform public.schools_update_student_profile(s,pupil_a,rev,'{"contact_phone":"+44 20 0000 0000"}');
 begin perform public.schools_update_student_profile(s,pupil_a,rev,'{"contact_phone":"+44 20 0000 0001"}'); raise exception 'Concurrent admin save was not blocked'; exception when serialization_failure then null; end;
 begin perform public.schools_review_student_profile_change(s,req,'approve'); raise exception 'Stale approval was not blocked'; exception when serialization_failure then null; end;
 perform public.schools_review_student_profile_change(s,req,'reject');
 perform set_config('request.jwt.claims',student_a,true);
 x:=public.schools_student_profile(s);
 if x->'last_request'->>'status' is distinct from 'rejected' then raise exception 'Rejected status not visible'; end if;
 req:=(public.schools_request_student_profile_change(s,pupil_a,x->>'revision','{"preferred_name":"Approved","contact_email":"pupil-a@example.invalid"}')->>'id')::uuid;
 perform set_config('request.jwt.claims',owner_jwt,true);
 perform public.schools_review_student_profile_change(s,req,'approve');
 perform set_config('request.jwt.claims',student_a,true);
 x:=public.schools_student_profile(s);
 if x->>'preferred_name' is distinct from 'Approved' or x->>'contact_email' is distinct from 'pupil-a@example.invalid'
    or x->>'contact_phone' is distinct from '+44 20 0000 0000' or x->'last_request'->>'status' is distinct from 'approved'
    then raise exception 'Approved changes not visible or existing contact overwritten'; end if;
 execute 'reset role';
end $$;
select 'student profile lifecycle passed' as result;
rollback;
