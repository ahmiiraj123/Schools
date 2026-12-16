\set ON_ERROR_STOP on
begin;
insert into auth.users(id) values ('03050000-0000-4000-8000-000000000001'),('03050000-0000-4000-8000-000000000002'),('03050000-0000-4000-8000-000000000003'),('03050000-0000-4000-8000-000000000004');
insert into public.schools(id,name,slug,status) values
 ('03050000-0000-4000-8000-000000000011','Admissions fixture','admissions-fixture','active'),
 ('03050000-0000-4000-8000-000000000012','Other school fixture','other-admissions-fixture','active');
insert into public.school_memberships values
 ('03050000-0000-4000-8000-000000000011','03050000-0000-4000-8000-000000000001','owner',true),
 ('03050000-0000-4000-8000-000000000011','03050000-0000-4000-8000-000000000002','receptionist',true),
 ('03050000-0000-4000-8000-000000000011','03050000-0000-4000-8000-000000000003','teacher',true),
 ('03050000-0000-4000-8000-000000000012','03050000-0000-4000-8000-000000000004','owner',true);
insert into public.school_branches(school_id,id,name) values
 ('03050000-0000-4000-8000-000000000011','03050000-0000-4000-8000-000000000021','Main'),
 ('03050000-0000-4000-8000-000000000011','03050000-0000-4000-8000-000000000022','Second'),
 ('03050000-0000-4000-8000-000000000012','03050000-0000-4000-8000-000000000023','Other');
insert into public.school_classes(school_id,id,branch_id,name,academic_year) values
 ('03050000-0000-4000-8000-000000000011','03050000-0000-4000-8000-000000000031','03050000-0000-4000-8000-000000000021','Target class','2026/27'),
 ('03050000-0000-4000-8000-000000000011','03050000-0000-4000-8000-000000000032','03050000-0000-4000-8000-000000000022','Wrong branch class','2026/27'),
 ('03050000-0000-4000-8000-000000000012','03050000-0000-4000-8000-000000000033','03050000-0000-4000-8000-000000000023','Other school class','2026/27');

set local role anon;
do $$begin
 begin perform public.schools_admissions_list('03050000-0000-4000-8000-000000000011'); raise exception 'Anonymous admission read succeeded'; exception when insufficient_privilege then null;end;
end$$;
set local role authenticated;
select set_config('request.jwt.claim.sub','03050000-0000-4000-8000-000000000001',true);
select public.schools_save_admission_details('03050000-0000-4000-8000-000000000011','03050000-0000-4000-8000-000000000021','Synthetic applicant','enquiry',null,null,
 '{"applicant_phone":"+44 020 0000","applicant_email":"student@example.invalid","guardian_name":"Synthetic guardian","guardian_phone":"020 0123","guardian_email":"guardian@example.invalid","previous_school":"Synthetic school","history_notes":"Academic fixture"}')->>'id' as application \gset
select set_config('test.admission',:'application',true);
select set_config('request.jwt.claim.sub','03050000-0000-4000-8000-000000000002',true);
do $$declare t uuid:='03050000-0000-4000-8000-000000000011'; a uuid:=current_setting('test.admission')::uuid; d jsonb; original_rev text;begin
 d:=public.schools_admission_details(t,a);
 if d#>>'{details,applicant_email}'<>'student@example.invalid' or (d->'details')?'previous_school' or (d->'details')?'history_notes' then raise exception 'Receptionist contact/history scope incorrect'; end if;
 original_rev:=d->>'revision';
 d:=public.schools_save_admission_details(t,'03050000-0000-4000-8000-000000000021','Synthetic applicant','applied',a,original_rev,'{"guardian_phone":"020 9999"}');
 if d->>'stage'<>'applied' or d#>>'{details,guardian_phone}'<>'020 9999' or d->>'revision'=original_rev then raise exception 'Application intake not retained';end if;
 begin perform public.schools_save_admission_details(t,'03050000-0000-4000-8000-000000000021','Synthetic applicant','accepted',a,d->>'revision','{}');raise exception 'Receptionist accepted application';exception when insufficient_privilege then null;end;
 begin perform public.schools_save_admission_details(t,'03050000-0000-4000-8000-000000000021','Synthetic applicant','applied',a,d->>'revision','{"history_notes":"forbidden"}');raise exception 'Receptionist edited history';exception when insufficient_privilege then null;end;
 if jsonb_array_length(public.schools_admissions_list(t,26,0,'applied','03050000-0000-4000-8000-000000000022'))<>0 then raise exception 'Wrong branch in list'; end if;
 if jsonb_array_length(public.schools_admissions_list(t,26,0,'applied','03050000-0000-4000-8000-000000000021'))<>1 then raise exception 'Selected branch missing row'; end if;
 if (public.schools_admissions_list(t)->0)?'details' then raise exception 'Contact details loaded in summary'; end if;
 begin perform public.schools_admissions_list(t,26,0,null,'03050000-0000-4000-8000-000000000023');raise exception 'Foreign branch accepted';exception when invalid_parameter_value then null;end;
 begin perform 1 from schools_private.admission_details;raise exception 'Direct PII read succeeded';exception when insufficient_privilege then null;end;
end$$;
select set_config('request.jwt.claim.sub','03050000-0000-4000-8000-000000000003',true);
do $$begin
 begin perform public.schools_admission_details('03050000-0000-4000-8000-000000000011',current_setting('test.admission')::uuid);raise exception 'Teacher accessed private admissions';exception when insufficient_privilege then null;end;
end$$;
select set_config('request.jwt.claim.sub','03050000-0000-4000-8000-000000000004',true);
do $$begin
 begin perform public.schools_admission_details('03050000-0000-4000-8000-000000000011',current_setting('test.admission')::uuid);raise exception 'Cross-school owner accessed private admissions';exception when insufficient_privilege then null;end;
 begin perform public.schools_admission_details('03050000-0000-4000-8000-000000000012',current_setting('test.admission')::uuid);raise exception 'Foreign admission resolved at own school';exception when no_data_found then null;end;
end$$;
select set_config('request.jwt.claim.sub','03050000-0000-4000-8000-000000000001',true);
do $$declare t uuid:='03050000-0000-4000-8000-000000000011';b uuid:='03050000-0000-4000-8000-000000000021'; a uuid:=current_setting('test.admission')::uuid;d jsonb; stale text; begin
 d:=public.schools_admission_details(t,a);
 if d#>>'{details,history_notes}'<>'Academic fixture' then raise exception 'Manager history lost';end if;
 stale:=d->>'revision';
 d:=public.schools_save_admission_details(t,b,'Synthetic applicant','interview',a,stale,'{}');
 begin perform public.schools_save_admission_details(t,b,'Synthetic applicant','accepted',a,stale,'{}');raise exception 'Stale app allowed';exception when serialization_failure then null;end;
 d:=public.schools_save_admission_details(t,b,'Synthetic applicant','accepted',a,d->>'revision','{}');
 if d->>'stage'<>'accepted' or (select stage from public.school_admissions where school_id=t and id=a)<>'approved' then raise exception 'Historical stage compatibility broken';end if;
 begin perform public.schools_enrol_admission_record(t,a,'03050000-0000-4000-8000-000000000032',d->>'revision',true);raise exception 'Wrong-branch enrolment allowed';exception when invalid_parameter_value then null;end;
 begin perform public.schools_enrol_admission_record(t,a,'03050000-0000-4000-8000-000000000033',d->>'revision',true);raise exception 'Wrong-school enrolment allowed';exception when invalid_parameter_value then null;end;
 d:=public.schools_save_admission_details(t,b,'Synthetic applicant','accepted',a,d->>'revision','{"applicant_email":"Guardian@Example.Invalid"}');
 begin perform public.schools_enrol_admission_record(t,a,'03050000-0000-4000-8000-000000000031',d->>'revision',true);raise exception 'Guardian email was attached to student login';exception when invalid_parameter_value then null;end;
 d:=public.schools_save_admission_details(t,b,'Synthetic applicant','accepted',a,d->>'revision','{"applicant_email":"student@example.invalid"}');
 d:=public.schools_enrol_admission_record(t,a,'03050000-0000-4000-8000-000000000031',d->>'revision',true);
 if d->>'stage'<>'enrolled' or d->>'student_number' !~ '^ST-[0-9A-F]{10}$' or d->>'student_login_email'<>'student@example.invalid' or (d->>'student_has_account')::boolean then raise exception 'Student enrolment contract incorrect';end if;
 begin perform public.schools_enrol_admission_record(t,a,'03050000-0000-4000-8000-000000000031',d->>'revision',true);raise exception 'Duplicate enrolment allowed';exception when invalid_parameter_value then null;end;
end$$;
reset role;
do $$begin
 if (select count(*) from public.school_students where school_id='03050000-0000-4000-8000-000000000011')<>1
 or (select count(*) from schools_private.admission_student_links)<>1
 or exists(select from public.school_students where user_id is not null)
 or exists(select from schools_private.guardians)
 or (select count(*) from auth.users)<>4 then raise exception 'Unexpected student, linked identity or guardian';end if;
 if exists(select 1 from schools_private.audit_log where action like '%example%') then raise exception 'PII written to action log'; end if;
end$$;
rollback;
