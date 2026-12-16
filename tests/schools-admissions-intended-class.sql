begin;
insert into auth.users(id) values ('13350000-0000-4000-8000-000000000001'),('13350000-0000-4000-8000-000000000002');
insert into public.schools(id,name,slug,status) values
 ('13350000-0000-4000-8000-000000000011','Intended class fixture','intended-class-fixture','active'),
 ('13350000-0000-4000-8000-000000000012','Foreign school fixture','foreign-intended-class-fixture','active');
insert into public.school_memberships values
 ('13350000-0000-4000-8000-000000000011','13350000-0000-4000-8000-000000000001','owner',true),
 ('13350000-0000-4000-8000-000000000011','13350000-0000-4000-8000-000000000002','receptionist',true);
insert into public.school_branches(school_id,id,name) values
 ('13350000-0000-4000-8000-000000000011','13350000-0000-4000-8000-000000000021','Main'),
 ('13350000-0000-4000-8000-000000000011','13350000-0000-4000-8000-000000000022','Other branch'),
 ('13350000-0000-4000-8000-000000000012','13350000-0000-4000-8000-000000000023','Other school');
insert into public.school_classes(school_id,id,branch_id,name,academic_year) values
 ('13350000-0000-4000-8000-000000000011','13350000-0000-4000-8000-000000000031','13350000-0000-4000-8000-000000000021','Grade 8 A','2026/27'),
 ('13350000-0000-4000-8000-000000000011','13350000-0000-4000-8000-000000000032','13350000-0000-4000-8000-000000000021','Grade 8 B','2026/27'),
 ('13350000-0000-4000-8000-000000000011','13350000-0000-4000-8000-000000000033','13350000-0000-4000-8000-000000000022','Second branch Grade 8','2026/27'),
 ('13350000-0000-4000-8000-000000000012','13350000-0000-4000-8000-000000000034','13350000-0000-4000-8000-000000000023','Foreign Grade 8','2026/27');
-- Disposable fixture only: reproduce a row that already existed before this migration.
alter table public.school_admissions disable trigger school_admissions_require_class;
insert into public.school_admissions(school_id,id,branch_id,applicant_name,stage)
 values('13350000-0000-4000-8000-000000000011','13350000-0000-4000-8000-000000000041','13350000-0000-4000-8000-000000000021','Historical application','approved');
alter table public.school_admissions enable trigger school_admissions_require_class;

set local role authenticated;
select set_config('request.jwt.claim.sub','13350000-0000-4000-8000-000000000001',true);
do $$
declare t uuid:='13350000-0000-4000-8000-000000000011'; b uuid:='13350000-0000-4000-8000-000000000021'; b2 uuid:='13350000-0000-4000-8000-000000000022';
 c uuid:='13350000-0000-4000-8000-000000000031'; c2 uuid:='13350000-0000-4000-8000-000000000032'; cb uuid:='13350000-0000-4000-8000-000000000033';
 foreign_class uuid:='13350000-0000-4000-8000-000000000034'; historical uuid:='13350000-0000-4000-8000-000000000041'; a uuid; row jsonb; rn jsonb;
begin
 begin perform public.schools_save_admission_details(t,b,'Missing class','applied',null,null,'{}');
  raise exception 'Missing intended class accepted'; exception when invalid_parameter_value then null; end;
 begin perform public.schools_save_admission(t,b,'Legacy bypass','enquiry',null);
  raise exception 'Legacy route bypassed intended class requirement'; exception when invalid_parameter_value then null; end;
 begin perform public.schools_save_admission_details(t,b,'Bad class','enquiry',null,null,jsonb_build_object('intended_class_id',cb));
  raise exception 'Wrong-branch intended class accepted'; exception when invalid_parameter_value then null; end;
 begin perform public.schools_save_admission_details(t,b,'Foreign class','enquiry',null,null,jsonb_build_object('intended_class_id',foreign_class));
  raise exception 'Foreign-tenant intended class accepted'; exception when invalid_parameter_value then null; end;
 begin perform public.schools_save_admission_details(t,b,'Bad report year','applied',null,null,jsonb_build_object('intended_class_id',c,'previous_academic_year','2025/29'));
  raise exception 'Invalid consecutive year accepted'; exception when invalid_parameter_value then null; end;
 begin perform public.schools_save_admission_details(t,b,'Long result','applied',null,null,jsonb_build_object('intended_class_id',c,'previous_result_summary',repeat('x',401)));
  raise exception 'Overlong result accepted'; exception when invalid_parameter_value then null; end;
 begin perform public.schools_save_admission_details(t,b,'No irrelevant fields','applied',null,null,jsonb_build_object('intended_class_id',c,'national_id','not-allowed'));
  raise exception 'Unexpected sensitive field accepted'; exception when invalid_parameter_value then null; end;
 row:=public.schools_save_admission_details(t,b,'Grade 8 fixture','applied',null,null,jsonb_build_object('intended_class_id',c,
  'previous_school','Previous school fixture','previous_grade','Grade 7','previous_academic_year','2025/26','previous_result_summary','Reviewed a synthetic report'));
 a:=(row->>'id')::uuid;
 perform set_config('fixture.intended_app',a::text,true);
 if (row->>'intended_class_id')::uuid<>c or row#>>'{details,previous_grade}'<>'Grade 7' then raise exception 'Expected application details missing';end if;
 rn:=public.schools_admissions_list(t,1,0,null,b,'pending');
 if (rn->0->>'id')::uuid<>a or rn->0->>'intended_class_name'<>'Grade 8 A' or (rn->0)?'details' then raise exception 'Filtered private summary incorrect';end if;
 if jsonb_array_length(public.schools_admissions_list(t,1,0,null,b2,'pending'))<>0 then raise exception 'Pending spilled across branches';end if;
 begin perform public.schools_save_admission_details(t,b2,'Grade 8 fixture','applied',a,row->>'revision','{}');
  raise exception 'Branch change without matching class accepted'; exception when invalid_parameter_value then null; end;
 row:=public.schools_save_admission_details(t,b2,'Grade 8 fixture','interview',a,row->>'revision',jsonb_build_object('intended_class_id',cb));
 if (row->>'intended_class_id')::uuid<>cb or (row->>'branch_id')::uuid<>b2 then raise exception 'Atomic branch and class change failed';end if;
 row:=public.schools_save_admission_details(t,b,'Grade 8 fixture','accepted',a,row->>'revision',jsonb_build_object('intended_class_id',c));
 if row->>'stage'<>'accepted' then raise exception 'Acceptance failed';end if;
 begin perform public.schools_enrol_admission_record(t,a,c2,row->>'revision',false);raise exception 'Chosen class override allowed';exception when invalid_parameter_value then null;end;
 begin perform public.schools_enrol_student(t,c2,'Client name',a);raise exception 'Legacy conversion bypassed intended class';exception when invalid_parameter_value then null;end;
 row:=public.schools_enrol_admission_record(p_school_id=>t,p_admission_id=>a,p_revision=>row->>'revision');
 if row->>'stage'<>'enrolled' or row->>'student_number'!~'^ST-[0-9A-F]{10}$' then raise exception 'Default enrolment failed';end if;
 if exists(select 1 from public.school_students st where st.school_id=t and st.id=(row->>'student_id')::uuid and st.class_id<>c) then raise exception 'Default enrolment went to wrong class';end if;
 rn:=public.schools_admissions_list(t,10,0,'accepted',b,null);
 if jsonb_array_length(rn)<>1 or (rn->0->>'id')::uuid<>historical then raise exception 'Exact Accepted history stage not isolated';end if;
 rn:=public.schools_admissions_list(t,10,0,'enrolled',b,'all');
 if jsonb_array_length(rn)<>1 or (rn->0->>'id')::uuid<>a then raise exception 'Exact Enrolled history stage not isolated';end if;
 if jsonb_array_length(public.schools_admissions_list(t,10,0,null,b,'accepted'))<>2 then raise exception 'Combined acceptance status incomplete';end if;
 row:=public.schools_admission_details(t,historical);
 if row->>'intended_class_id' is not null then raise exception 'Historical intent guessed';end if;
 begin perform public.schools_enrol_admission_record(t,historical,null,row->>'revision',false);raise exception 'Legacy conversion guessed a class';exception when invalid_parameter_value then null;end;
 row:=public.schools_enrol_admission_record(t,historical,c2,row->>'revision',false);
 if row->>'stage'<>'enrolled' then raise exception 'Eligible legacy branch class was not accepted';end if;
end;
$$;
select set_config('request.jwt.claim.sub','13350000-0000-4000-8000-000000000002',true);
do $$
declare t uuid:='13350000-0000-4000-8000-000000000011'; b uuid:='13350000-0000-4000-8000-000000000021'; c uuid:='13350000-0000-4000-8000-000000000031'; d jsonb;
begin
 d:=public.schools_admission_details(t,current_setting('fixture.intended_app')::uuid);
 if (d->'details') ?| array['previous_school','previous_grade','previous_academic_year','previous_result_summary'] then raise exception 'Educational data leaked to reception';end if;
 begin perform public.schools_save_admission_details(t,b,'History restricted','enquiry',null,null,jsonb_build_object('intended_class_id',c,'previous_grade','Grade 7'));
  raise exception 'Reception could write educational history'; exception when insufficient_privilege then null;end;
 d:=public.schools_save_admission_details(t,b,'New reception enquiry','enquiry',null,null,jsonb_build_object('intended_class_id',c,'applicant_email','fixture@example.invalid'));
 if d->>'stage'<>'enquiry' or (d->>'intended_class_id')::uuid<>c then raise exception 'Reception intake did not save intent';end if;
end;
$$;
reset role;
do $$
begin
 begin update public.school_classes set branch_id='13350000-0000-4000-8000-000000000022' where id='13350000-0000-4000-8000-000000000031';
  raise exception 'Direct class rebranch bypassed intended scope';exception when foreign_key_violation then null;end;
 if (select count(*) from auth.users)<>2 or exists(select 1 from public.school_students where user_id is not null) then raise exception 'Unexpected account binding';end if;
end;
$$;
rollback;
