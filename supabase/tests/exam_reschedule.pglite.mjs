// Run with PGlite installed, or point PGLITE_MODULE at its index.js file URL.
import {readFileSync} from 'node:fs';
const {PGlite}=await import(process.env.PGLITE_MODULE||'@electric-sql/pglite');
const db=new PGlite();
const source=readFileSync(new URL('../migrations/20261215232600_schools_academic_operations.sql',import.meta.url),'utf8');
await db.exec(`
create role anon;create role authenticated;
create schema schools_private;create schema auth;grant usage on schema schools_private,auth to authenticated;
create type public.school_role as enum ('owner','administrator','teacher','student');
create function auth.uid() returns uuid language sql stable as $$select coalesce(nullif(current_setting('qa.actor',true),''),'70000000-0000-4000-8000-000000000001')::uuid$$;
create function schools_private.has_role(t uuid,roles public.school_role[]) returns boolean language sql stable as $$select t='10000000-0000-4000-8000-000000000001'::uuid and current_setting('qa.role')::public.school_role=any(roles)$$;
create function schools_private.planning_zone(uuid) returns text language sql stable as $$select 'UTC'::text$$;
create table schools_private.exam_correction_audit(school_id uuid,action text,target_id uuid);
create function schools_private.log_write(uuid,text,uuid) returns void language sql as $$insert into schools_private.exam_correction_audit values ($1,$2,$3)$$;
create table schools_private.teacher_panel_preferences(school_id uuid,teacher_user_id uuid,panels text[]);
create table public.school_teacher_subjects(school_id uuid,class_id uuid,subject_id uuid,teacher_user_id uuid);
create table public.school_classes(school_id uuid,id uuid,branch_id uuid,name text,primary key(school_id,id));
create table public.school_subjects(school_id uuid,id uuid,name text,primary key(school_id,id));
create table public.school_class_subjects(school_id uuid,class_id uuid,subject_id uuid);
create table public.school_students(school_id uuid,class_id uuid,id uuid,display_name text);
grant select on public.school_classes,public.school_subjects,public.school_class_subjects,public.school_students to authenticated;
create function schools_private.academic_lead(uuid) returns boolean language sql stable as $$ select $1='10000000-0000-4000-8000-000000000001'::uuid and current_setting('qa.role') in ('owner','administrator') $$;
create function schools_private.academic_teacher(uuid,uuid) returns boolean language sql stable as $$select $1='10000000-0000-4000-8000-000000000001'::uuid and $2='20000000-0000-4000-8000-000000000001'::uuid and current_setting('qa.role')='teacher'$$;
create function schools_private.academic_read_class(uuid,uuid) returns boolean language sql stable as $$select $1='10000000-0000-4000-8000-000000000001'::uuid and $2='20000000-0000-4000-8000-000000000001'::uuid and current_setting('qa.role')='student'$$;
create function schools_private.can_read_student(uuid,uuid) returns boolean language sql stable as $$select schools_private.academic_lead($1) or current_setting('qa.role')='teacher' or ($2='30000000-0000-4000-8000-000000000001'::uuid and current_setting('qa.role')='student')$$;
`);
await db.exec(source.slice(source.indexOf('create table public.school_exams'),source.indexOf('create index school_exam_results_student')));
await db.exec(source.slice(source.indexOf('alter table public.school_exams enable row level security'),source.lastIndexOf('commit;')));
await db.exec(readFileSync(new URL('../migrations/20261217007500_schools_grouped_exams.sql',import.meta.url),'utf8'));
await db.exec(`
insert into public.school_classes values
 ('10000000-0000-4000-8000-000000000001','20000000-0000-4000-8000-000000000001','40000000-0000-4000-8000-000000000001','Grade 8 A'),
 ('10000000-0000-4000-8000-000000000001','20000000-0000-4000-8000-000000000002','40000000-0000-4000-8000-000000000002','Grade 9');
insert into public.school_students values
 ('10000000-0000-4000-8000-000000000001','20000000-0000-4000-8000-000000000001','30000000-0000-4000-8000-000000000001','Pupil 1'),
 ('10000000-0000-4000-8000-000000000001','20000000-0000-4000-8000-000000000001','30000000-0000-4000-8000-000000000002','Pupil 2'),
 ('10000000-0000-4000-8000-000000000001','20000000-0000-4000-8000-000000000002','30000000-0000-4000-8000-000000000003','Other grade');
insert into public.school_subjects values
 ('10000000-0000-4000-8000-000000000001','50000000-0000-4000-8000-000000000001','Maths'),
 ('10000000-0000-4000-8000-000000000001','50000000-0000-4000-8000-000000000002','English'),
 ('10000000-0000-4000-8000-000000000001','50000000-0000-4000-8000-000000000003','Physics');
insert into public.school_teacher_subjects values ('10000000-0000-4000-8000-000000000001','20000000-0000-4000-8000-000000000001','50000000-0000-4000-8000-000000000001','70000000-0000-4000-8000-000000000001');
insert into public.school_class_subjects
 select school_id,'20000000-0000-4000-8000-000000000001',id from public.school_subjects where name in ('Maths','English');
`);
await db.exec(readFileSync(new URL('../migrations/20261217008000_schools_exam_schedule_results.sql',import.meta.url),'utf8'));
const initial=readFileSync(new URL('exam_schedule_results.sql',import.meta.url),'utf8');
const boundary=initial.lastIndexOf("select set_config('qa.role','owner',false);");
await db.exec(initial.slice(0,boundary));
await db.exec(initial.slice(boundary));
console.log('Exam rescheduling, authorization, stale version protection, live date visibility and published date locks passed.');
await db.exec(readFileSync(new URL('../migrations/20261217014000_schools_exam_result_corrections.sql',import.meta.url),'utf8'));
await db.exec(readFileSync(new URL('exam_result_corrections.sql',import.meta.url),'utf8'));
await db.exec(readFileSync(new URL('../migrations/20261217017500_schools_reschedule_exam_paper.sql',import.meta.url),'utf8'));
await db.exec(readFileSync(new URL('exam_reschedule.sql',import.meta.url),'utf8'));
await db.exec(readFileSync(new URL('../migrations/20261217017000_schools_exam_schedule_history.sql',import.meta.url),'utf8'));
await db.exec(readFileSync(new URL('exam_schedule_history.sql',import.meta.url),'utf8'));
console.log('Published schedule history, one-record latest, no overlap and branch privacy passed.');
await db.close();
