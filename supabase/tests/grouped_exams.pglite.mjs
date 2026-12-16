// Run with PGlite installed, or point PGLITE_MODULE at its index.js file URL.
import {readFileSync} from 'node:fs';
const {PGlite}=await import(process.env.PGLITE_MODULE||'@electric-sql/pglite');
const db=new PGlite();
const source=readFileSync(new URL('../migrations/20261215232600_schools_academic_operations.sql',import.meta.url),'utf8');
await db.exec(`
create role anon;create role authenticated;
create schema schools_private;grant usage on schema schools_private to authenticated;
create table public.school_classes(school_id uuid,id uuid,branch_id uuid,name text,primary key(school_id,id));
create table public.school_subjects(school_id uuid,id uuid,name text,primary key(school_id,id));
create table public.school_class_subjects(school_id uuid,class_id uuid,subject_id uuid);
create table public.school_students(school_id uuid,class_id uuid,id uuid,display_name text);
grant select on public.school_classes,public.school_subjects,public.school_class_subjects,public.school_students to authenticated;
create function schools_private.academic_lead(uuid) returns boolean language sql stable as $$ select $1='10000000-0000-4000-8000-000000000001'::uuid and current_setting('qa.role')='owner' $$;
create function schools_private.academic_teacher(uuid,uuid) returns boolean language sql stable as $$select false$$;
create function schools_private.academic_read_class(uuid,uuid) returns boolean language sql stable as $$select $1='10000000-0000-4000-8000-000000000001'::uuid and $2='20000000-0000-4000-8000-000000000001'::uuid and current_setting('qa.role')='student'$$;
create function schools_private.can_read_student(uuid,uuid) returns boolean language sql stable as $$select schools_private.academic_lead($1) or ($2='30000000-0000-4000-8000-000000000001'::uuid and current_setting('qa.role')='student')$$;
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
insert into public.school_class_subjects
 select school_id,'20000000-0000-4000-8000-000000000001',id from public.school_subjects where name in ('Maths','English');
`);
await db.exec(readFileSync(new URL('grouped_exams.sql',import.meta.url),'utf8'));
console.log('Grouped exams: transactional creation, grade/tenant scope, unique subjects, per-subject publishing, marks lock, student privacy and legacy results passed.');
await db.close();
