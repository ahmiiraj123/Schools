import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
const {PGlite}=await import(process.env.PGLITE_MODULE||'@electric-sql/pglite');
const db=new PGlite();
const id=n=>'65000000-0000-0000-0000-'+String(n).padStart(12,'0');
const [s,other,c,c2,pupil,peer,viewer,staff,wrong,subject,empty,foreign]=Array.from({length:12},(_,i)=>id(i+1));
await db.exec(`
create role anon;create role authenticated;create role service_role;
create schema auth;create schema schools_private;
create function auth.uid() returns uuid language sql as $$select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid$$;
create type public.school_role as enum ('student','teacher');
create function schools_private.has_role(uuid,public.school_role[]) returns bool language sql as $$select $1='${s}' and 'student'=any($2) and auth.uid()='${viewer}'$$;
create function schools_private.planning_zone(uuid) returns text language sql as $$select 'UTC'$$;
create function schools_private.leave_adjusted_status(text,bool) returns text language sql as $$select case when $2 then 'excused' else $1 end$$;
create function schools_private.register_leave_covers(uuid,uuid,timestamptz,timestamptz) returns bool language sql as $$select false$$;
create table public.school_students(school_id uuid,class_id uuid,id uuid,user_id uuid);
create table public.school_class_subjects(school_id uuid,class_id uuid,subject_id uuid);
create table public.school_subjects(school_id uuid,id uuid,name text);
create table public.school_teacher_subjects(school_id uuid,class_id uuid,subject_id uuid,teacher_user_id uuid);
create table public.school_memberships(school_id uuid,user_id uuid,role public.school_role,active bool);
create table public.school_staff_directory(school_id uuid,user_id uuid,display_name text);
create table public.school_lessons(school_id uuid,class_id uuid,id uuid,begins_at timestamptz,ends_at timestamptz);
create table schools_private.student_class_history(school_id uuid,student_id uuid,class_id uuid);
create table schools_private.lesson_attendance_publications(school_id uuid,lesson_id uuid,published_at timestamptz,pupil_ids uuid[]);
create table schools_private.lesson_attendance(school_id uuid,lesson_id uuid,student_id uuid,status text,teacher_draft bool);
create table schools_private.lesson_attendance_corrections(school_id uuid,lesson_id uuid,student_id uuid,status text,corrected_at timestamptz,id uuid default gen_random_uuid());
insert into public.school_students values ('${s}','${c}','${pupil}','${viewer}'),('${s}','${c2}','${peer}','${wrong}');
insert into public.school_subjects values ('${s}','${subject}','Maths'),('${s}','${empty}','Arts'),('${s}','${foreign}','Other class subject');
insert into public.school_class_subjects values ('${s}','${c}','${subject}'),('${s}','${c}','${empty}'),('${s}','${c2}','${foreign}');
insert into public.school_memberships values ('${s}','${staff}','teacher',true),('${s}','${wrong}','teacher',false);
insert into public.school_staff_directory values ('${s}','${staff}','Test Teacher'),('${s}','${wrong}','Inactive Teacher'),('${other}','${staff}','Other Tenant Teacher');
insert into public.school_teacher_subjects values ('${s}','${c}','${subject}','${staff}'),('${s}','${c}','${subject}','${wrong}');
`);
const pub=readFileSync(new URL('../migrations/20261216233500_schools_attendance_publication.sql',import.meta.url),'utf8');
const i=pub.indexOf('create function schools_private.visible_register_status(');
await db.exec(pub.slice(i,pub.indexOf('$$;',pub.indexOf('as $$',i)+5)+3));
for(let n=20;n<=28;n++){
 const classId=n===26?c2:c,when=n===27?"now()+interval '1 day'":n===28?"date_trunc('month',now())-interval '1 minute'":"now()-interval '1 minute'";
 await db.exec(`insert into public.school_lessons values ('${s}','${classId}','${id(n)}',${when},${when}+interval '30 seconds');`);
}
await db.exec(`
insert into schools_private.lesson_attendance values
 ('${s}','${id(20)}','${pupil}','present',true),
 ('${s}','${id(21)}','${pupil}','present',true),
 ('${s}','${id(22)}','${pupil}','absent',true),
 ('${s}','${id(23)}','${pupil}','excused',false),
 ('${s}','${id(24)}','${peer}','present',false),
 ('${s}','${id(25)}','${pupil}','absent',true),
 ('${s}','${id(26)}','${pupil}','absent',false),
 ('${s}','${id(27)}','${pupil}','absent',false),
 ('${s}','${id(28)}','${pupil}','absent',false);
insert into schools_private.lesson_attendance_publications values
 ('${s}','${id(20)}',now(),array['${pupil}'::uuid]),('${s}','${id(22)}',now(),array['${pupil}'::uuid]),
 ('${s}','${id(25)}',now(),array['${peer}'::uuid]);
insert into schools_private.lesson_attendance_corrections(school_id,lesson_id,student_id,status,corrected_at) values
 ('${s}','${id(22)}','${pupil}','late',now());
`);
await db.exec(readFileSync(new URL('../migrations/20261218235200_schools_my_class_details.sql',import.meta.url),'utf8'));
await db.exec(`set role authenticated;set request.jwt.claim.sub='${viewer}'`);
const run=async(a=s,b=c)=>(await db.query('select public.schools_my_class_details($1,$2) value',[a,b])).rows[0].value;
const data=await run();assert.deepEqual(data.subjects,[{name:'Arts',teacher_names:[]},{name:'Maths',teacher_names:['Test Teacher']}]);
const {month_start,...counts}=data.attendance;assert.match(month_start,/^\d{4}-\d\d-01$/);
assert.deepEqual(counts,{present:1,absent:0,late:1,excused:1,unmarked:2});
const denied=e=>e.code==='42501';
await assert.rejects(run(s,c2),denied);await assert.rejects(run(other,c),denied);
await db.exec(`set request.jwt.claim.sub='${staff}'`);await assert.rejects(run(),denied);
await db.exec(`reset role;set role anon;set request.jwt.claim.sub='${viewer}'`);await assert.rejects(run(),denied);
await db.close();
console.log('My Class details: scoped subjects/display names, ended periods, hidden drafts, corrections, roster, month and role denial passed.');
