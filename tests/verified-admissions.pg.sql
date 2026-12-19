\set ON_ERROR_STOP on
create role anon;
create role authenticated;
create role service_role;
create schema schools_private;
create schema auth;
create type public.school_role as enum ('student','owner','administrator');
create table public.schools(id uuid primary key, open boolean not null);
create table public.school_branches(school_id uuid,id uuid,name text,primary key(school_id,id));
create table public.school_classes(school_id uuid,branch_id uuid,id uuid,name text,academic_year text);
create table public.school_admissions(id uuid primary key default gen_random_uuid(),school_id uuid,branch_id uuid,applicant_name text,stage text,details jsonb);
create function schools_private.has_role(t uuid,roles public.school_role[]) returns boolean language sql stable as $$
 select t='10000000-0000-0000-0000-000000000001'::uuid
 and 'owner'=any(roles) and current_setting('test.school_owner',true)='yes'
$$;
create function public.schools_public_admissions_state(t uuid) returns jsonb language sql stable as $$
 select jsonb_build_object('open',s.open) from public.schools s where s.id=t
$$;
create function schools_private.admission_clean_details(v jsonb,a boolean) returns jsonb language sql as $$
 select coalesce(jsonb_object_agg(key,case when value='""'::jsonb then 'null'::jsonb else value end),'{}'::jsonb) from jsonb_each(v)
$$;
create function public.schools_save_admission_details(t uuid,b uuid,n text,s text,a uuid,r text,d jsonb) returns jsonb language sql as $$
 insert into public.school_admissions(school_id,branch_id,applicant_name,stage,details) values(t,b,n,s,d)
 returning jsonb_build_object('id',id)
$$;
\ir ../supabase/migrations/20261219003500_schools_verified_admission_intake.sql
insert into public.schools values
 ('10000000-0000-0000-0000-000000000001',true),('10000000-0000-0000-0000-000000000002',true);
insert into public.school_branches values
 ('10000000-0000-0000-0000-000000000001','20000000-0000-0000-0000-000000000001','Main'),
 ('10000000-0000-0000-0000-000000000002','20000000-0000-0000-0000-000000000002','Other');
insert into public.school_classes values
 ('10000000-0000-0000-0000-000000000001','20000000-0000-0000-0000-000000000001','40000000-0000-0000-0000-000000000001','Grade 4','2026'),
 ('10000000-0000-0000-0000-000000000002','20000000-0000-0000-0000-000000000002','40000000-0000-0000-0000-000000000002','Other Grade','2026');
do $$ begin
 if has_function_privilege('anon','public.schools_verified_admission_draft(uuid,text,uuid,integer,jsonb)','EXECUTE')
  or has_function_privilege('authenticated','public.schools_submit_verified_admission(uuid,text,uuid,jsonb)','EXECUTE') then
   raise exception 'Unverified clients have draft or submit access';
 end if;
end $$;
set role service_role;
do $$
declare
 t uuid:='10000000-0000-0000-0000-000000000001';
 i uuid:='30000000-0000-0000-0000-000000000001';
 v text:='guardian@example.test';
 d jsonb;
 g jsonb:='{"contact_name":"Example Guardian","applicant_type":"guardian","eligibility_confirmed":true,"guardian_phone":"+44 123"}';
 p jsonb:='{"branch_id":"20000000-0000-0000-0000-000000000001","applicant_name":"Example Child","intended_grade":"Grade 4","applicant_phone":"0123"}';
begin
 begin
  perform public.schools_verified_admission_draft(t,v,i,2,p);
  raise exception 'Steps can be bypassed';
 exception when insufficient_privilege then null;
 end;
 begin
  perform public.schools_verified_admission_draft(t,v,i,1,g-'eligibility_confirmed');
  raise exception 'Unattested contact accepted';
 exception when invalid_parameter_value then null;
 end;
 perform public.schools_verified_admission_draft(t,v,i,1,g);
 if public.schools_verified_admission_draft(t,'other@example.test',i)->'draft' is distinct from '{}'::jsonb then raise exception 'Cross-email draft read';end if;
 begin
  perform public.schools_verified_admission_draft(t,v,i,2,p||'{"branch_id":"20000000-0000-0000-0000-000000000002"}');
  raise exception 'Cross-school branch accepted';
 exception when invalid_parameter_value then null;
 end;
 perform public.schools_verified_admission_draft(t,v,i,2,p);
 begin
  perform public.schools_submit_verified_admission(t,v,i,'{"confirmed":true}');
  raise exception 'Skipped optional education step accepted';
 exception when invalid_parameter_value then null;
 end;
 perform public.schools_verified_admission_draft(t,v,i,3,'{"previous_school":"Previous School","previous_grade":"Grade 3","previous_result_summary":"Completed"}');
 if public.schools_verified_admission_draft(t,v,i)->'draft'->>'applicant_name' is distinct from 'Example Child' then raise exception 'Draft unavailable';end if;
end;
$$;
reset role;
set role authenticated;
set test.school_owner='yes';
do $$ begin
 if public.schools_verified_admissions_review('10000000-0000-0000-0000-000000000001','list') is distinct from '[]'::jsonb
  then raise exception 'Draft visible to owner';end if;
end $$;
reset role;
set role service_role;
do $$
declare
 t uuid:='10000000-0000-0000-0000-000000000001';
 i uuid:='30000000-0000-0000-0000-000000000001';
 v text:='guardian@example.test'; r jsonb;
begin
 begin
  perform public.schools_submit_verified_admission(t,v,i,'{}');
  raise exception 'Unconfirmed intake accepted';
 exception when invalid_parameter_value then null;
 end;
 r:=public.schools_submit_verified_admission(t,v,i,'{"confirmed":true}');
 if r->>'reference' is null or r->>'status' is distinct from 'submitted'
  or r is distinct from public.schools_submit_verified_admission(t,v,i,'{"confirmed":true}') then raise exception 'Unstable result';end if;
end;
$$;
reset role;
do $$ begin
 if exists(select 1 from public.school_admissions) then raise exception 'Submission bypassed review';end if;
end $$;
set role authenticated;
set test.school_owner='yes';
do $$
declare
 t uuid:='10000000-0000-0000-0000-000000000001';
 i uuid:='30000000-0000-0000-0000-000000000001';
 r jsonb;
begin
 begin
  perform public.schools_verified_admissions_review('10000000-0000-0000-0000-000000000002','list');
  raise exception 'Cross-school owner can review';
 exception when insufficient_privilege then null;
 end;
 if public.schools_verified_admissions_review(t,'list')->0->>'applicant_name' is distinct from 'Example Child' then raise exception 'Submitted application unavailable';end if;
 if jsonb_array_length(public.schools_verified_admissions_review(t,'classes',i))<>1 then raise exception 'Class options not branch scoped';end if;
 begin
  perform public.schools_verified_admissions_review(t,'promote',i,0,'40000000-0000-0000-0000-000000000002');
  raise exception 'Other school class accepted';
 exception when invalid_parameter_value then null;
 end;
 r:=public.schools_verified_admissions_review(t,'promote',i,0,'40000000-0000-0000-0000-000000000001');
 if r->>'admission_id' is null or r->>'status' is distinct from 'applied'
  or r is distinct from public.schools_verified_admissions_review(t,'promote',i) then raise exception 'Duplicate or missing Admissions hand-off';end if;
end;
$$;
reset role;
do $$ begin
 if (select count(*) from public.school_admissions where stage='applied')<>1 then raise exception 'Wrong internal admission stage';end if;
 if not exists(select 1 from public.school_admissions where details->>'guardian_email'='guardian@example.test'
  and not (details?'applicant_email') and details->>'guardian_phone'='+44 123' and details->>'applicant_phone'='0123'
  and details->>'previous_grade'='Grade 3' and details->>'previous_school'='Previous School'
  and details->>'previous_result_summary'='Completed' and details->>'intended_class_id'='40000000-0000-0000-0000-000000000001') then
  raise exception 'Private details not copied or guardian email used as applicant login';
 end if;
end $$;
set role service_role;
do $$
declare t uuid:='10000000-0000-0000-0000-000000000001'; i uuid:='30000000-0000-0000-0000-000000000002'; v text:='adult@example.test';
begin
 perform public.schools_verified_admission_draft(t,v,i,1,'{"contact_name":"Example Adult","applicant_type":"self","eligibility_confirmed":true}');
 perform public.schools_verified_admission_draft(t,v,i,2,'{"branch_id":"20000000-0000-0000-0000-000000000001","applicant_name":"Example Adult","intended_grade":"Grade 4"}');
 perform public.schools_verified_admission_draft(t,v,i,3,'{}');
 perform public.schools_submit_verified_admission(t,v,i,'{"confirmed":true}');
end;
$$;
reset role;
set role authenticated;
do $$
begin
 perform public.schools_verified_admissions_review('10000000-0000-0000-0000-000000000001','promote','30000000-0000-0000-0000-000000000002',0,'40000000-0000-0000-0000-000000000001');
end;
$$;
reset role;
do $$ begin
 if not exists(select 1 from public.school_admissions where applicant_name='Example Adult'
   and details->>'applicant_email'='adult@example.test' and not (details?'guardian_email')) then
   raise exception 'Adult verified email did not map to applicant email';
 end if;
end $$;
