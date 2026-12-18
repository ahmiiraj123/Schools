import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {PGlite} from '@electric-sql/pglite';
const db=new PGlite();
const id=n=>'00000000-0000-4000-8000-'+String(n).padStart(12,'0');
await db.exec(`
 create schema schools_private; create schema auth;
 create function auth.uid() returns uuid language sql stable as $$ select '${id(10)}'::uuid $$;
 create table public.school_students(school_id uuid,id uuid,user_id uuid);
 create table public.school_lessons(school_id uuid,id uuid,class_id uuid,subject_id uuid,teacher_user_id uuid,begins_at timestamptz,ends_at timestamptz);
 create table public.school_subjects(school_id uuid,id uuid,name text);
 create table public.school_classes(school_id uuid,id uuid,name text);
 create table public.school_staff_directory(school_id uuid,user_id uuid,display_name text);
 create table schools_private.lesson_attendance_publications(school_id uuid,lesson_id uuid,pupil_ids uuid[],published_at timestamptz);
 create table schools_private.lesson_attendance(school_id uuid,lesson_id uuid,student_id uuid,status text,teacher_draft bool);
 create table schools_private.lesson_attendance_corrections(school_id uuid,lesson_id uuid,student_id uuid,status text);
 create table schools_private.lesson_feedback(school_id uuid,lesson_id uuid,student_id uuid);
 create function schools_private.visible_register_status(t uuid,l uuid,p uuid,begins timestamptz,mark text,draft bool,sealed timestamptz) returns text language sql stable as $$
 select coalesce((select status from schools_private.lesson_attendance_corrections where school_id=t and lesson_id=l and student_id=p),case when draft and sealed is null then null else mark end) $$;
 insert into public.school_students values ('${id(1)}','${id(11)}','${id(10)}'),('${id(2)}','${id(22)}','${id(20)}');
 insert into public.school_subjects values ('${id(1)}','${id(31)}','Math'),('${id(2)}','${id(32)}','Math');
 insert into public.school_classes values ('${id(1)}','${id(41)}','Class'),('${id(2)}','${id(42)}','Other class');
 insert into public.school_lessons
 select '${id(1)}',('00000000-0000-4000-8000-'||lpad(i::text,12,'0'))::uuid,'${id(41)}','${id(31)}','${id(50)}',now()-interval '4 hours',case when i=107 then now()+interval '1 hour' when i=108 then now()-interval '8 days' else now()-interval '1 hour' end from generate_series(101,110)i;
 update public.school_lessons set begins_at=ends_at-interval '1 hour';
 insert into schools_private.lesson_attendance_corrections values
 ('${id(1)}','${id(101)}','${id(11)}','present'),
 ('${id(1)}','${id(106)}','${id(11)}','absent'),
 ('${id(1)}','${id(107)}','${id(11)}','present'),
 ('${id(1)}','${id(108)}','${id(11)}','present'),
 ('${id(1)}','${id(109)}','${id(11)}','present'),
 ('${id(1)}','${id(110)}','${id(22)}','present');
 insert into schools_private.lesson_attendance values
 ('${id(1)}','${id(102)}','${id(11)}','present',false),
 ('${id(1)}','${id(103)}','${id(11)}','present',true),
 ('${id(1)}','${id(104)}','${id(11)}','present',true),
 ('${id(1)}','${id(105)}','${id(11)}','present',false),
 ('${id(1)}','${id(106)}','${id(11)}','present',false);
 insert into schools_private.lesson_attendance_publications values
 ('${id(1)}','${id(104)}',array['${id(11)}'::uuid],now()),
 ('${id(1)}','${id(105)}',array['${id(22)}'::uuid],now());
 insert into schools_private.lesson_feedback values ('${id(1)}','${id(109)}','${id(11)}');
`);
await db.exec(readFileSync(new URL('../supabase/migrations/20261218232000_schools_lesson_feedback_visible_present.sql',import.meta.url),'utf8'));
const call=async (school,target=null)=>(await db.query('select lesson_id from schools_private.eligible_lesson_feedback($1,$2)',[school,target])).rows.map(r=>r.lesson_id).sort();
assert.deepEqual(await call(id(1)),[id(101),id(102),id(104)]);
assert.deepEqual(await call(id(1),id(101)),[id(101)]);
assert.deepEqual(await call(id(1),id(103)),[]);
assert.deepEqual(await call(id(2)),[]);
await db.close();
console.log('PASS: corrections, non-draft Present, and published marks qualify; hidden drafts, other students, prior submission, and expired or future lessons do not.');
