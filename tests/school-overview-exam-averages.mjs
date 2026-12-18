import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {PGlite} from '@electric-sql/pglite';
const db=new PGlite(),id=n=>'00000000-0000-4000-8000-'+String(n).padStart(12,'0');
await db.exec(`
 create role authenticated;create role anon;create role service_role;create schema auth;create schema schools_private;
 create type public.school_role as enum ('student','teacher');
 create function auth.uid() returns uuid language sql stable as $$select nullif(current_setting('app.actor',true),'')::uuid$$;
 create function schools_private.has_role(t uuid,roles public.school_role[]) returns bool language sql stable as $$select t='${id(1)}'::uuid and auth.uid()='${id(10)}'::uuid$$;
 create function schools_private.planning_zone(t uuid) returns text language sql stable as $$select 'UTC'$$;
 create table public.school_students(school_id uuid,id uuid,user_id uuid);
 create table public.school_exam_groups(school_id uuid,id uuid,name text);
 create table public.school_exams(school_id uuid,id uuid,class_id uuid,subject_id uuid,group_id uuid,name text,published bool,results_published_at timestamptz,scheduled_at timestamptz);
 create table public.school_exam_results(school_id uuid,exam_id uuid,student_id uuid,score_percent numeric);
 insert into public.school_students values ('${id(1)}','${id(11)}','${id(10)}'),('${id(1)}','${id(12)}','${id(20)}');
 insert into public.school_exam_groups values ('${id(1)}','${id(70)}','Midterm'),('${id(1)}','${id(71)}','Final');
 insert into public.school_exams values
 ('${id(1)}','${id(31)}','${id(90)}','${id(50)}','${id(70)}','Math',true,now(),now()),
 ('${id(1)}','${id(32)}','${id(90)}','${id(51)}','${id(70)}','Science',true,now(),now()),
 ('${id(1)}','${id(33)}','${id(90)}','${id(52)}','${id(70)}','English',false,null,now()),
 ('${id(1)}','${id(34)}','${id(90)}','${id(51)}','${id(71)}','Science',true,now()-interval '1 day',now()-interval '1 day');
 insert into public.school_exam_results values
 ('${id(1)}','${id(31)}','${id(11)}',80),('${id(1)}','${id(32)}','${id(11)}',60),
 ('${id(1)}','${id(33)}','${id(11)}',0),('${id(1)}','${id(31)}','${id(12)}',10),
 ('${id(1)}','${id(34)}','${id(11)}',55);
`);
await db.exec(readFileSync(new URL('../supabase/migrations/20261218235700_schools_my_exam_averages.sql',import.meta.url),'utf8'));
await db.exec(`set app.actor='${id(10)}';set role authenticated;`);
const call=async t=>(await db.query('select public.schools_my_exam_averages($1) as summaries',[t])).rows[0].summaries;
const got=await call(id(1));
assert.deepEqual(got.map(x=>[x.name,x.average_percent,x.published_subjects]),[['Midterm',70,2],['Final',55,1]]);
assert.ok(got.every(x=>Object.keys(x).sort().join(',')==='average_percent,name,published_subjects,release_day'));
await assert.rejects(call(id(2)),{code:'42501'});
await db.exec('reset role;set role anon');
await assert.rejects(call(id(1)),{code:'42501'});
await db.close();
console.log('PASS: grouped averages exclude hidden and unrelated marks; no raw marks or identifiers; access scoped.');
