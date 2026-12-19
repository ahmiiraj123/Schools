import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
const {PGlite}=await import(process.env.PGLITE_MODULE||'@electric-sql/pglite');
const db=new PGlite();
const id=n=>'10000000-0000-0000-0000-'+String(n).padStart(12,'0');
const [S,T,C,D,U,V,W,P,Q,A,B,F,X,Y,Z,L,M,N,E]=[1,2,3,4,5,6,7,8,9,10,11,12,13,14,15,16,17,18,19].map(id);
await db.exec(`
 create role anon;create role authenticated;create role service_role;
 create schema auth;create schema schools_private;grant usage on schema schools_private,auth to authenticated;
 create function auth.uid() returns uuid language sql stable as $$select nullif(current_setting('test.uid',true),'')::uuid$$;
 create type public.school_role as enum ('student','parent','owner');
 create table public.school_memberships(school_id uuid,user_id uuid,role public.school_role,active bool);
 create function schools_private.has_role(t uuid,roles public.school_role[]) returns boolean language sql stable security definer set search_path='' as $$
 select exists(select from public.school_memberships m where m.school_id=t and m.user_id=auth.uid() and m.active and m.role=any(roles))$$;
 create function schools_private.planning_zone(t uuid) returns text language sql stable as $$select 'Europe/London'$$;
 create function schools_private.visible_register_status(s uuid,l uuid,p uuid,b timestamptz,status text,teacher_draft bool,published_at timestamptz)
 returns text language sql stable as $$ select case when not teacher_draft or published_at is not null then status end $$;
 create table public.school_students(school_id uuid,id uuid,class_id uuid,user_id uuid,display_name text);
 create table schools_private.guardians(school_id uuid,student_id uuid,guardian_user_id uuid,verified_at timestamptz);
 create table schools_private.student_class_history(school_id uuid,student_id uuid,class_id uuid);
 create table public.school_lessons(school_id uuid,id uuid,class_id uuid,subject_id uuid,begins_at timestamptz,ends_at timestamptz);
 create table public.school_subjects(school_id uuid,id uuid,name text);
 create table schools_private.lesson_attendance_publications(school_id uuid,lesson_id uuid,published_at timestamptz,pupil_ids uuid[]);
 create table schools_private.lesson_attendance(school_id uuid,lesson_id uuid,student_id uuid,status text,teacher_draft bool);
 create table schools_private.lesson_attendance_corrections(school_id uuid,lesson_id uuid,student_id uuid);
 create table public.school_attendance(school_id uuid,student_id uuid,day date,status text);
 insert into public.school_students values
 ('${S}','${A}','${C}','${U}','First Child'),('${S}','${B}','${C}','${V}','Second Child'),
 ('${S}','${F}','${D}','${W}','Unrelated Pupil'),('${T}','${E}','${C}',null,'Foreign Pupil');
 insert into public.school_memberships values
 ('${S}','${U}','student',true),('${S}','${P}','parent',true),('${S}','${Q}','parent',false),('${T}','${P}','parent',true);
 insert into schools_private.guardians values
 ('${S}','${A}','${P}',now()),('${S}','${B}','${P}',now()),
 ('${S}','${F}','${P}',now()+interval '1 day'),('${S}','${A}','${Q}',now()),
 ('${S}','${E}','${P}',now());
 insert into public.school_subjects values ('${S}','${X}','English'),('${S}','${Y}','Maths'),('${S}','${Z}','Other class');
 insert into public.school_lessons values
 ('${S}','${L}','${C}','${X}',current_date-2+time '09:00',current_date-2+time '10:00'),
 ('${S}','${M}','${C}','${Y}',current_date-2+time '11:00',current_date-2+time '12:00'),
 ('${S}','${N}','${D}','${Z}',current_date-2+time '11:00',current_date-2+time '12:00');
 insert into schools_private.lesson_attendance_publications values
 ('${S}','${L}',now(),array['${A}','${B}']::uuid[]);
 insert into schools_private.lesson_attendance values
 ('${S}','${L}','${A}','present',false),('${S}','${L}','${B}','absent',false),
 ('${S}','${M}','${A}','late',true),('${S}','${N}','${F}','present',false);
`);
const file=name=>readFileSync(new URL('../supabase/migrations/'+name,import.meta.url),'utf8');
await db.exec(file('20261217006000_schools_student_attendance_calendar.sql'));
await db.exec(file('20261218235500_schools_student_attendance_lesson_counts.sql'));
const day=(await db.query("select (current_date-2)::text as d")).rows[0].d;
const actor=(user,role='authenticated')=>db.exec(`reset role;set test.uid='${user}';set role ${role}`);
const call=(name,values)=>db.query('select public.'+name+'('+values.map((_,i)=>'$'+(i+1)).join(',')+') as v',values).then(x=>x.rows[0].v);
const studentSummary=()=>call('schools_my_attendance_summary',[S,'month',day]);
const studentDay=()=>call('schools_my_attendance_day',[S,day]);
await actor(U);const ownSummary=await studentSummary(),ownDay=await studentDay();
await db.exec('reset role');
await db.exec(file('20261219010700_schools_guardian_attendance_calendar.sql'));
await actor(U);assert.deepEqual(await studentSummary(),ownSummary);assert.deepEqual(await studentDay(),ownDay);
const children=(school=S)=>call('schools_guardian_attendance_children',[school]);
const summary=(child=A,school=S)=>call('schools_guardian_attendance_summary',[school,child,day]);
const detail=(child=A,school=S)=>call('schools_guardian_attendance_day',[school,child,day]);
const denied={code:'42501'};
await assert.rejects(children(),denied);
await actor(P);
assert.deepEqual(await children(),[{id:A,display_name:'First Child'},{id:B,display_name:'Second Child'}]);
assert.deepEqual(await children(T),[]);
assert.deepEqual(await summary(),ownSummary); assert.deepEqual(await detail(),ownDay);
assert.deepEqual((await detail()).lessons.map(x=>[x.subject,x.status]),[['English','present'],['Maths','unmarked']]);
assert.deepEqual((await detail(B)).lessons.map(x=>[x.subject,x.status]),[['English','absent'],['Maths','unmarked']]);
for(const f of [summary,detail]){
 await assert.rejects(f(F),denied);await assert.rejects(f(E),denied);await assert.rejects(f(A,T),denied);await assert.rejects(f(E,T),denied);
}
await assert.rejects(db.query('select schools_private.attendance_day_for_pupil($1,$2,$3,$4)',[S,A,C,day]),denied);
await db.exec(`reset role;delete from schools_private.guardians where student_id='${A}' and guardian_user_id='${P}'`);
await actor(P);assert.deepEqual(await children(),[{id:B,display_name:'Second Child'}]);await assert.rejects(summary(),denied);await assert.rejects(detail(),denied);
await actor(Q);await assert.rejects(children(),denied);await assert.rejects(summary(),denied);
await actor(P,'anon');await assert.rejects(children(),denied);await assert.rejects(detail(),denied);
await db.close();
console.log('PASS: unchanged Student outputs, verified Guardian child sets, same-school/day masking, direct-helper denial, and immediate revoke/disabled/anonymous denial.');
