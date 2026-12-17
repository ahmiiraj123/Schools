const {PGlite}=await import(process.env.PGLITE_MODULE||'@electric-sql/pglite');
import {readFileSync} from 'node:fs';
import assert from 'node:assert/strict';
const db=new PGlite();
await db.exec(`
create role authenticated;create role anon;create role service_role;
create schema auth;create schema schools_private;
create function auth.uid() returns uuid language sql as $$select nullif(current_setting('app.actor',true),'')::uuid$$;
create type public.school_role as enum ('student','teacher','owner','administrator');
create table public.schools(id uuid primary key);
create table public.school_memberships(school_id uuid,user_id uuid,role public.school_role);
create function schools_private.has_role(uuid,public.school_role[]) returns boolean language sql as $$select exists(select from public.school_memberships where school_id=$1 and user_id=auth.uid() and role=any($2))$$;
create function schools_private.planning_zone(uuid) returns text language sql as $$select 'Asia/Karachi'::text$$;
create function schools_private.lock_attendance_register(uuid,uuid) returns void language sql as $$select$$;
create function schools_private.visible_register_status(uuid,uuid,uuid,timestamptz,text,boolean,timestamptz) returns text language sql as $$select case when $7 is not null then $5 end$$;
create table public.school_students(school_id uuid,id uuid,user_id uuid);
create table public.school_lessons(school_id uuid,id uuid,teacher_user_id uuid,subject_id uuid,class_id uuid,begins_at timestamptz,ends_at timestamptz);
create table public.school_subjects(school_id uuid,id uuid,name text);
create table public.school_classes(school_id uuid,id uuid,name text);
create table public.school_staff_directory(school_id uuid,user_id uuid,display_name text);
create table schools_private.employee_attendance(school_id uuid,employee_id uuid,work_date date,status text);
create table schools_private.lesson_attendance_publications(school_id uuid,lesson_id uuid,pupil_ids uuid[],published_at timestamptz);
create table schools_private.lesson_attendance(school_id uuid,lesson_id uuid,student_id uuid,status text,teacher_draft bool);
`);
await db.exec(readFileSync(new URL('../migrations/20261217040000_schools_lesson_feedback.sql',import.meta.url),'utf8'));
await db.exec(readFileSync(new URL('../migrations/20261217040100_schools_teacher_attendance_summary.sql',import.meta.url),'utf8'));
const id=n=>'00000000-0000-4000-8000-'+String(n).padStart(12,'0');
const [school,other,student,teacher,owner,lesson,sub,cl,absent,future,unpublished]=[1,2,3,4,5,6,7,8,9,10,11].map(id);
const q=s=>db.query(s);
const auth=async uid=>{await db.exec("reset role; set app.actor='"+uid+"'; set role authenticated");};
const pending=async tenant=>(await q("select public.schools_my_lesson_feedback('"+tenant+"') j")).rows[0].j;
const submit=(l,a=4)=>q("select public.schools_submit_lesson_feedback('"+school+"','"+l+"',"+a+",3,2,1) j");
await db.exec(`
 insert into public.schools values ('${school}'),('${other}');
 insert into public.school_memberships values ('${school}','${student}','student'),('${school}','${teacher}','teacher'),('${school}','${owner}','owner');
 insert into public.school_students values('${school}','${student}','${student}');
 insert into public.school_subjects values('${school}','${sub}','Math');
 insert into public.school_classes values('${school}','${cl}','Grade 8');
 insert into public.school_staff_directory values('${school}','${teacher}','Cover teacher');
 insert into public.school_lessons select '${school}',u,'${teacher}','${sub}','${cl}',now()-interval '2 hours',
  case when u='${future}' then now()+interval '1 hour' else now()-interval '1 hour' end
  from unnest(array['${lesson}','${absent}','${future}','${unpublished}']::uuid[]) u;
 insert into schools_private.lesson_attendance_publications select '${school}',id,array['${student}']::uuid[],now()
  from public.school_lessons where id<>'${unpublished}';
 insert into schools_private.lesson_attendance select '${school}',id,'${student}',case when id='${absent}' then 'absent' else 'present' end,false from public.school_lessons;
`);
await auth(student);
assert.equal((await pending(school))[0].teacher_name,'Cover teacher');
assert.deepEqual((await pending(school)).map(x=>x.lesson_id),[lesson]);
await assert.rejects(()=>pending(other),{code:'42501'});
for(const l of [absent,future,unpublished])await assert.rejects(()=>submit(l),{code:'42501'});
await assert.rejects(()=>submit(lesson,6),{code:'22023'});
assert.deepEqual((await submit(lesson)).rows[0].j,{submitted:true});
await assert.rejects(()=>submit(lesson),{code:'42501'});
assert.deepEqual(await pending(school),[]);
await assert.rejects(()=>q('select * from schools_private.lesson_feedback'),{code:'42501'});
await db.exec('reset role;');
const month="date_trunc('month',now() at time zone 'Asia/Karachi')::date";
await db.exec(`insert into schools_private.lesson_feedback select '${school}',gen_random_uuid(),gen_random_uuid(),'${teacher}',m,5,3,4,2
 from (values((${month}-interval '2 months')::date,5),((${month}-interval '3 months')::date,4),(${month},5)) dates(m,n)
 cross join lateral generate_series(1,n);`);
await db.exec(`insert into schools_private.lesson_feedback select f.school_id,gen_random_uuid(),f.student_id,f.teacher_id,f.lesson_month,1,3,4,2
 from (select * from schools_private.lesson_feedback where teacher_satisfaction=5 and lesson_month=(${month}-interval '2 months')::date limit 1) f
 cross join generate_series(1,9);`);
const summary=async(name,tenant=school)=>(await q("select public."+name+"('"+tenant+"') j")).rows[0].j;
await db.exec(`insert into schools_private.employee_attendance values
 ('${school}','${teacher}',(now() at time zone 'Asia/Karachi')::date,'present'),
 ('${school}','${student}',(now() at time zone 'Asia/Karachi')::date,'absent'),
 ('${other}','${teacher}',(now() at time zone 'Asia/Karachi')::date,'absent'),
 ('${school}','${teacher}',(now() at time zone 'Asia/Karachi')::date+3,'absent');`);
await auth(teacher);
const ownAttendance=await summary('schools_my_teacher_attendance_summary');
assert.equal(ownAttendance.length,1);
assert.equal(ownAttendance[0].present,1);
assert.equal(ownAttendance[0].absent,0);
await assert.rejects(()=>summary('schools_my_teacher_attendance_summary',other),{code:'42501'});
const t=await summary('schools_my_teacher_feedback_summary');
assert.equal(t.length,1);
assert.deepEqual(Object.keys(t[0]).sort(),['month','teacher_clarity','teacher_satisfaction']);
assert.equal(t[0].teacher_satisfaction,4.3);
await assert.rejects(()=>summary('schools_school_feedback_summary'),{code:'42501'});
await assert.rejects(()=>summary('schools_my_teacher_feedback_summary',other),{code:'42501'});
await auth(owner);
await assert.rejects(()=>summary('schools_my_teacher_attendance_summary'),{code:'42501'});
const s=await summary('schools_school_feedback_summary');
assert.equal(s.length,1);
assert.deepEqual(Object.keys(s[0]).sort(),['month','school_environment','school_resources']);
assert.equal(s[0].school_environment,4);
await db.exec('reset role; set role anon;');
await assert.rejects(()=>pending(school),{code:'42501'});
await db.close();
console.log('Feedback: ownership, timing, eligibility, duplicate protection, suppression, safe grants and aggregate shapes passed.');
