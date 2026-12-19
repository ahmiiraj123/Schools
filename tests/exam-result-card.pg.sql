\set ON_ERROR_STOP on
-- Standalone fixture: use only a disposable, empty PostgreSQL database.
create role anon;
create role authenticated;
create role service_role;
create schema auth;
create schema extensions;
create schema schools_private;
create extension pgcrypto with schema extensions;
create function auth.uid() returns uuid language sql stable as
$$select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid$$;
create type public.school_role as enum ('student','administrator');
create table public.schools(id uuid primary key,name text,status text);
create table public.school_students(school_id uuid,id uuid,user_id uuid,display_name text,student_number text,primary key(school_id,id),unique(school_id,user_id));
create table public.school_memberships(school_id uuid,user_id uuid,role public.school_role,active boolean);
create table public.school_classes(school_id uuid,id uuid,name text);
create table public.school_subjects(school_id uuid,id uuid,name text);
create table public.school_exam_groups(school_id uuid,id uuid,name text,passing_percentage numeric);
create table public.school_exams(school_id uuid,id uuid,class_id uuid,subject_id uuid,group_id uuid,name text,scheduled_at timestamptz,results_published_at timestamptz,published boolean);
create table public.school_exam_results(school_id uuid,class_id uuid,exam_id uuid,student_id uuid,score_percent numeric);
create function schools_private.has_role(t uuid,roles public.school_role[]) returns boolean
language sql stable security definer as $$
 select exists(select 1 from public.school_memberships m join public.schools s on s.id=m.school_id
 where m.school_id=t and m.role=any(roles) and m.user_id=auth.uid() and m.active and s.status='active')
$$;

\ir ../supabase/migrations/20261219001500_schools_exam_result_cards.sql
create function schools_private.planning_zone(uuid) returns text language sql stable as $$select 'Asia/Karachi'::text$$;
\ir ../supabase/migrations/20261219004500_schools_result_card_direct_sharing.sql
\ir ../supabase/migrations/20261219005500_schools_result_verification_release_date.sql
\ir ../supabase/migrations/20261219005600_schools_result_card_shareable_qr.sql

insert into public.schools values
 ('10000000-0000-0000-0000-000000000001','Alpha Synthetic School','active'),
 ('10000000-0000-0000-0000-000000000002','Beta Synthetic School','active');
insert into public.school_students values
 ('10000000-0000-0000-0000-000000000001','20000000-0000-0000-0000-000000000001','30000000-0000-0000-0000-000000000001','Fixture Student Alpha','ALPHA-1'),
 ('10000000-0000-0000-0000-000000000001','20000000-0000-0000-0000-000000000002','30000000-0000-0000-0000-000000000002','Fixture Student Other','ALPHA-2'),
 ('10000000-0000-0000-0000-000000000002','20000000-0000-0000-0000-000000000003','30000000-0000-0000-0000-000000000003','Fixture Student Beta','BETA-1');
insert into public.school_memberships select school_id,user_id,'student',true from public.school_students;
insert into public.school_memberships values ('10000000-0000-0000-0000-000000000001','30000000-0000-0000-0000-000000000004','administrator',true);
insert into public.school_classes values ('10000000-0000-0000-0000-000000000001','40000000-0000-0000-0000-000000000001','A1');
insert into public.school_subjects values ('10000000-0000-0000-0000-000000000001','50000000-0000-0000-0000-000000000001','Mathematics');
insert into public.school_exam_groups values ('10000000-0000-0000-0000-000000000001','60000000-0000-0000-0000-000000000001','Midterms',55);
insert into public.school_exams values
 ('10000000-0000-0000-0000-000000000001','70000000-0000-0000-0000-000000000001','40000000-0000-0000-0000-000000000001','50000000-0000-0000-0000-000000000001','60000000-0000-0000-0000-000000000001','Paper 1','2026-12-01T01:00:00Z','2026-12-16T23:30:00Z',true),
 ('10000000-0000-0000-0000-000000000001','70000000-0000-0000-0000-000000000002','40000000-0000-0000-0000-000000000001','50000000-0000-0000-0000-000000000001',null,'Legacy',now(),now(),true);
insert into public.school_exam_results values
 ('10000000-0000-0000-0000-000000000001','40000000-0000-0000-0000-000000000001','70000000-0000-0000-0000-000000000001','20000000-0000-0000-0000-000000000001',83),
 ('10000000-0000-0000-0000-000000000001','40000000-0000-0000-0000-000000000001','70000000-0000-0000-0000-000000000001','20000000-0000-0000-0000-000000000002',73),
 ('10000000-0000-0000-0000-000000000001','40000000-0000-0000-0000-000000000001','70000000-0000-0000-0000-000000000002','20000000-0000-0000-0000-000000000001',90);

set role authenticated;
set request.jwt.claim.sub='30000000-0000-0000-0000-000000000001';
do $$
declare
 issued jsonb; resolved jsonb; token text; legacy_token text;
 school uuid:='10000000-0000-0000-0000-000000000001';
 exam uuid:='60000000-0000-0000-0000-000000000001';
 legacy_exam uuid:='70000000-0000-0000-0000-000000000002';
begin
 begin
  perform public.schools_issue_exam_result_card('10000000-0000-0000-0000-000000000002',exam,false);
  raise exception 'Cross-school issuance accepted';
 exception when insufficient_privilege then null;
 end;
 issued:=public.schools_issue_exam_result_card(school,exam,false);
 token:=issued->>'token';
 if token is null or token!~'^[0-9a-f]{64}$' or issued->>'reference' is null
   or (select count(*) from jsonb_object_keys(issued))<>2 then raise exception 'Invalid issue contract';end if;
 perform set_config('test.result_card_token',token,false);
 resolved:=public.schools_resolve_my_exam_result_card(school,token);
 if resolved is null or resolved->>'exam_id'<>exam::text or resolved->>'legacy'<>'false'
   or resolved->>'reference'<>issued->>'reference' or resolved->>'student_name'<>'Fixture Student Alpha'
   or resolved->'subjects'<>jsonb_build_array(jsonb_build_object('subject','Mathematics','score_percent',83))
   then raise exception 'Incorrect student comparison';end if;
 legacy_token:=public.schools_issue_exam_result_card(school,legacy_exam,true)->>'token';
 if public.schools_resolve_my_exam_result_card(school,legacy_token)->>'legacy' is distinct from 'true' then raise exception 'Legacy exam card unavailable';end if;
end
$$;
set request.jwt.claim.sub='30000000-0000-0000-0000-000000000002';
do $$begin
 if public.schools_resolve_my_exam_result_card('10000000-0000-0000-0000-000000000001',current_setting('test.result_card_token')) is not null then raise exception 'Other student can resolve';end if;
end$$;
set request.jwt.claim.sub='30000000-0000-0000-0000-000000000004';
do $$begin
 begin
  perform public.schools_issue_exam_result_card('10000000-0000-0000-0000-000000000001','60000000-0000-0000-0000-000000000001',false);
  raise exception 'Admin can issue';
 exception when insufficient_privilege then null;
 end;
end$$;
reset role;
set role anon;
reset request.jwt.claim.sub;
do $$
declare
 token text:=current_setting('test.result_card_token'); proof jsonb;
begin
 proof:=public.schools_verify_exam_result_card(token);
 if proof->>'verified' is distinct from 'true' or proof->>'school_name'<>'Alpha Synthetic School'
    or proof->>'exam_name'<>'Midterms' or not (proof ?& array['verified','school_name','exam_name','issued_at','reference'])
    or (select count(*) from jsonb_object_keys(proof))<>6 or proof->>'result_released_on' is distinct from '2026-12-17' then raise exception 'Public verification returns wrong data';end if;
 if public.schools_verify_exam_result_card((case when left(token,1)='0' then '1' else '0' end)||substr(token,2))<>'{"verified":false}'::jsonb
   or public.schools_verify_exam_result_card('bad')<>'{"verified":false}'::jsonb then raise exception 'Tampered token verified';end if;
 if has_function_privilege(current_user,'public.schools_issue_exam_result_card(uuid,uuid,boolean)','EXECUTE')
   or has_function_privilege(current_user,'public.schools_resolve_my_exam_result_card(uuid,text)','EXECUTE')
   or has_table_privilege(current_user,(select c.oid from pg_class c join pg_namespace n on n.oid=c.relnamespace where n.nspname='schools_private' and c.relname='exam_result_card_issues'),'SELECT')
   then raise exception 'Anonymous role can use private facilities';end if;
end
$$;
reset role;
set role authenticated;
set request.jwt.claim.sub='30000000-0000-0000-0000-000000000001';
do $$declare shared jsonb;begin
 shared:=public.schools_issue_shared_exam_result_card('10000000-0000-0000-0000-000000000001','60000000-0000-0000-0000-000000000001');
 if shared->>'marks_shared_until' is null then raise exception 'No expiry';end if;
 perform set_config('test.shared_card',shared->>'token',false);
 perform set_config('test.linked_card',public.schools_issue_linked_exam_result_card('10000000-0000-0000-0000-000000000001','60000000-0000-0000-0000-000000000001')->>'token',false);
 perform set_config('test.expiring_card',public.schools_issue_shared_exam_result_card('10000000-0000-0000-0000-000000000001','60000000-0000-0000-0000-000000000001')->>'token',false);
end$$;
reset role;
update schools_private.exam_result_card_issues set issued_at=statement_timestamp()-interval '32 days',marks_shared_until=statement_timestamp()-interval '2 days'
 where token_hash=extensions.digest(current_setting('test.expiring_card'),'sha256');
update schools_private.exam_result_card_issues set issued_at=statement_timestamp()-interval '10 years'
 where token_hash=extensions.digest(current_setting('test.linked_card'),'sha256');
set role anon;
reset request.jwt.claim.sub;
do $$declare v jsonb;begin
 v:=public.schools_verify_exam_result_card(current_setting('test.linked_card'));
 if v->>'marks_access' is distinct from 'link' or v ? 'marks_shared_until'
  or v->'subjects' is distinct from '[{"subject":"Mathematics","score_percent":83}]'::jsonb
  or v ?| array['student_name','student_id','student_number','passing_percentage']
  then raise exception 'Non-expiring QR scope mismatch';end if;
 if has_function_privilege(current_user,'public.schools_issue_linked_exam_result_card(uuid,uuid,boolean)','EXECUTE')
 then raise exception 'Anonymous can issue a permanent share';end if;
 v:=public.schools_verify_exam_result_card(current_setting('test.shared_card'));
 if v->'subjects' is distinct from '[{"subject":"Mathematics","score_percent":83}]'::jsonb
  or (select count(*) from jsonb_object_keys(v))<>8 or v->>'result_released_on' is distinct from '2026-12-17' or v ?| array['student_name','student_id','student_number','passing_percentage']
  then raise exception 'Direct share reveals wrong data: %',v;end if;
 if public.schools_verify_exam_result_card(current_setting('test.expiring_card')) ? 'subjects' or
  public.schools_verify_exam_result_card(current_setting('test.result_card_token')) ? 'subjects'
  then raise exception 'Expired or private card revealed scores';end if;
 if has_function_privilege(current_user,'public.schools_issue_shared_exam_result_card(uuid,uuid,boolean)','EXECUTE')
  then raise exception 'Anonymous share issuance';end if;
end$$;
reset role;
update public.school_exam_results set score_percent=84
 where exam_id='70000000-0000-0000-0000-000000000001' and student_id='20000000-0000-0000-0000-000000000001';
do $$begin
 if public.schools_verify_exam_result_card(current_setting('test.result_card_token'))<>'{"verified":false}'::jsonb or
 public.schools_verify_exam_result_card(current_setting('test.shared_card'))<>'{"verified":false}'::jsonb or
 public.schools_verify_exam_result_card(current_setting('test.linked_card'))<>'{"verified":false}'::jsonb then raise exception 'Corrected score did not invalidate the copied card';end if;
end$$;
set role authenticated;
set request.jwt.claim.sub='30000000-0000-0000-0000-000000000001';
do $$begin
 perform set_config('test.fresh_card_token',public.schools_issue_exam_result_card('10000000-0000-0000-0000-000000000001','60000000-0000-0000-0000-000000000001',false)->>'token',false);
end$$;
reset role;
update public.school_exams set published=false where id='70000000-0000-0000-0000-000000000001';
do $$begin
 if public.schools_verify_exam_result_card(current_setting('test.fresh_card_token'))<>'{"verified":false}'::jsonb then raise exception 'Unpublished result still verified';end if;
end$$;
