import {readFileSync} from 'node:fs';
import assert from 'node:assert/strict';
const {PGlite}=await import(process.env.PGLITE_MODULE||'@electric-sql/pglite');
const db=new PGlite();
const u=n=>'40000000-0000-0000-0000-'+String(n).padStart(12,'0');
const [school,branch,otherBranch,klass,otherClass,subject,lesson,second,admin,teacher,elsewhere]=Array.from({length:11},(_,i)=>u(i+1));
const q=x=>"'"+x+"'";
await db.exec(`
create role anon; create role authenticated;
create schema auth; create schema schools_private;
create function auth.uid() returns uuid language sql stable as $$select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid$$;
create function schools_private.attendance_is_staff(uuid) returns boolean language sql stable as $$select $1=${q(school)} and auth.uid()=${q(admin)}$$;
create function schools_private.visible_register_status(uuid,uuid,uuid,timestamptz,text,boolean,timestamptz)
returns text language sql stable as $$select $5$$;
create table school_branches(school_id uuid,id uuid,name text);
create table school_classes(school_id uuid,id uuid,branch_id uuid,name text);
create table school_subjects(school_id uuid,id uuid,name text);
create table school_lessons(school_id uuid,id uuid,class_id uuid,subject_id uuid,begins_at timestamptz);
create table school_students(school_id uuid,id uuid,class_id uuid,display_name text,student_number text);
create table schools_private.lesson_attendance_publications(school_id uuid,lesson_id uuid,published_at timestamptz,pupil_ids uuid[]);
create table schools_private.lesson_attendance(school_id uuid,lesson_id uuid,student_id uuid,status text,teacher_draft boolean);
insert into school_branches values (${q(school)},${q(branch)},'Barnala'),(${q(school)},${q(otherBranch)},'Bhimber');
insert into school_classes values (${q(school)},${q(klass)},${q(branch)},'Grade 8'),(${q(school)},${q(otherClass)},${q(otherBranch)},'Grade 5');
insert into school_subjects values (${q(school)},${q(subject)},'Maths');
insert into school_lessons values (${q(school)},${q(lesson)},${q(klass)},${q(subject)},'2026-12-17 10:00Z'),(${q(school)},${q(second)},${q(klass)},${q(subject)},'2026-12-17 12:00Z');
`);
for(let i=1;i<=53;i++)await db.exec(`
insert into school_students values (${q(school)},${q(u(100+i))},${q(i===53?otherClass:klass)},'Pupil ${String(i).padStart(2,'0')}','S${i}');
insert into schools_private.lesson_attendance values
(${q(school)},${q(lesson)},${q(u(100+i))},'absent',false),
(${q(school)},${q(second)},${q(u(100+i))},'${i===52?'present':'absent'}',false);
`);
// Freeze the first roster, then move an absent pupil to the other branch.
await db.exec(`insert into schools_private.lesson_attendance_publications
 select ${q(school)},${q(lesson)},'2026-12-17 11:00Z',array_agg(id) from school_students where class_id=${q(klass)};
 update school_students set class_id=${q(otherClass)} where id=${q(u(101))};`);
await db.exec(readFileSync(new URL('../migrations/20261217023000_schools_attendance_status_drilldown.sql',import.meta.url),'utf8'));
const claim=async id=>db.exec(`set role authenticated; set request.jwt.claim.sub=${q(id)}`);
const load=async({s=school,b=branch,c=null,mark='absent',skip=0,day='2026-12-17'}={})=>
 (await db.query('select public.schools_attendance_status_roster($1,$2,$3,$4,$5,50,$6) result',[s,day,b,c,mark,skip])).rows[0].result;
await claim(admin);
const first=await load({c:klass}),secondPage=await load({c:klass,skip:50});
assert.equal(first.roster.length,50);assert.equal(first.has_more,true);
assert.equal(secondPage.roster.length,1);assert.equal(secondPage.has_more,false);
assert.equal(first.roster[0].class_name,'Grade 8');assert.equal(first.roster[0].student_id,u(101));
assert.equal(secondPage.roster[0].student_id,u(151));
assert.equal((await load({mark:'present'})).roster[0].student_id,u(152));
assert.equal((await load({b:otherBranch})).roster.length,0);
assert.equal((await load({day:'2026-12-16'})).roster.length,0);
await assert.rejects(load({c:otherClass}),error=>error.code==='22023');
await assert.rejects(load({s:elsewhere}),error=>error.code==='42501');
await claim(teacher);await assert.rejects(load(),error=>error.code==='42501');
await db.close();
console.log('Attendance drilldown: pagination, frozen roster, period precedence, branch/date scope and role denial passed.');
