import {readFileSync} from 'node:fs';
import assert from 'node:assert/strict';
const {PGlite}=await import(process.env.PGLITE_MODULE||'@electric-sql/pglite');
const db=new PGlite();
const uuid=n=>"'41000000-0000-0000-0000-"+String(n).padStart(12,'0')+"'";
const [school,branch,otherBranch,klass,emptyClass,unlinked,otherClass,teacher,otherTeacher,subject,cover]=Array.from({length:11},(_,i)=>uuid(i+1));
await db.exec(`
create role anon;
create role authenticated;
create schema auth;
create schema schools_private;
create type school_role as enum ('teacher','student');
create function auth.uid() returns uuid language sql stable as $$select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid$$;
create function schools_private.has_role(uuid,school_role[]) returns boolean language sql stable as $$select $1=${school} and auth.uid()=${teacher}$$;
create function schools_private.planning_zone(uuid) returns text language sql stable as $$select 'Asia/Karachi'::text$$;
create table school_branches(school_id uuid,id uuid,name text);
create table school_classes(school_id uuid,id uuid,branch_id uuid,name text);
create table school_subjects(school_id uuid,id uuid,name text);
create table school_lessons(school_id uuid,id uuid,class_id uuid,subject_id uuid,branch_id uuid,teacher_user_id uuid,begins_at timestamptz,ends_at timestamptz,room text);
create table schools_private.current_teacher_classes(school_id uuid,class_id uuid,teacher_user_id uuid);
create table schools_private.teacher_panel_preferences(school_id uuid,teacher_user_id uuid,panels text[]);
create function schools_private.attendance_owns_subject_lesson(uuid,uuid,uuid,uuid) returns boolean language sql stable as $$select $3=auth.uid() and $4=${subject}$$;
create function schools_private.period_cover_for_actor(uuid,uuid,uuid,uuid,uuid) returns boolean language sql stable as $$select $4=auth.uid() and $2=${uuid(24)}$$;
insert into school_branches values (${school},${branch},'Barnala'),(${school},${otherBranch},'Bhimber');
insert into school_classes values (${school},${klass},${branch},'Grade 8 A'),(${school},${emptyClass},${branch},'Grade 7'),(${school},${unlinked},${branch},'Unlinked'),(${school},${otherClass},${otherBranch},'Grade 8 A');
insert into schools_private.current_teacher_classes values (${school},${klass},${teacher}),(${school},${emptyClass},${teacher}),(${school},${otherClass},${teacher}),(${school},${unlinked},${otherTeacher});
insert into school_subjects values (${school},${subject},'Maths'),(${school},${cover},'Cover subject');
insert into school_lessons values
(${school},${uuid(21)},${klass},${subject},${branch},${teacher},now(),now()+interval '45 min','Mine'),
(${school},${uuid(22)},${klass},${subject},${branch},${otherTeacher},now(),now()+interval '45 min','Not mine'),
(${school},${uuid(23)},${klass},${subject},${branch},${teacher},now()+interval '45 days',now()+interval '46 days','Too far'),
(${school},${uuid(24)},${klass},${cover},${branch},${teacher},now(),now()+interval '45 min','Cover'),
(${school},${uuid(25)},${klass},${cover},${branch},${teacher},now(),now()+interval '45 min','Not linked subject');
`);
await db.exec(readFileSync(new URL('../migrations/20261217023500_schools_teacher_class_timetable.sql',import.meta.url),'utf8'));
const load=async (b="null",k="null",s=school)=>(await db.query(`select public.schools_teacher_class_timetable(${s},${b},${k}) result`)).rows[0].result;
await db.exec(`set role authenticated; set request.jwt.claim.sub=${teacher}`);
assert.equal((await load()).classes.length,3);
assert.deepEqual((await load(branch)).classes.map(x=>x.name),['Grade 7','Grade 8 A']);
assert.deepEqual((await load(branch,klass)).slots.map(x=>x.room),['Mine','Cover']);
assert.equal((await load(branch,emptyClass)).slots.length,0);
await assert.rejects(load(branch,unlinked),e=>e.code==='42501');
await assert.rejects(load(branch,otherClass),e=>e.code==='42501');
await assert.rejects(load(branch,klass,uuid(40)),e=>e.code==='42501');
await db.exec(`reset role; insert into schools_private.teacher_panel_preferences values (${school},${teacher},array['attendance']); set role authenticated;`);
await assert.rejects(load(),e=>e.code==='42501');
await db.exec('reset role;set role anon;');
await assert.rejects(load(),e=>e.code==='42501');
await db.close();
console.log('Teacher timetable database: linked classes, own lessons, class/branch/tenant denial, timetable flags and substitute scope passed.');
