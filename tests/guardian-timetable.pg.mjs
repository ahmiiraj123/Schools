import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
const {PGlite}=await import(process.env.PGLITE_MODULE||'@electric-sql/pglite');
const db=new PGlite();
await db.exec("set time zone 'Europe/London'");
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
await db.exec(`
 create table public.school_classes(school_id uuid,id uuid,branch_id uuid,name text);
 create table public.school_rolling_timetables(school_id uuid,branch_id uuid,active bool);
 alter table public.school_lessons add column branch_id uuid;
 alter table public.school_lessons add column room text;
 insert into public.school_classes values ('${S}','${C}','${id(20)}','Grade 8 A'),('${S}','${D}','${id(21)}','Other class');
 insert into public.school_rolling_timetables values ('${S}','${id(20)}',true),('${S}','${id(21)}',true);
 update public.school_lessons set branch_id=case when class_id='${C}' then '${id(20)}'::uuid else '${id(21)}'::uuid end,room='A1';
 insert into public.school_lessons(school_id,id,class_id,subject_id,begins_at,ends_at,branch_id,room) values
 ('${S}','${id(22)}','${C}','${X}',current_date+1+time '09:00',current_date+1+time '10:00','${id(20)}','A2'),
 ('${S}','${id(23)}','${C}','${X}',current_date+1+time '11:00',current_date+1+time '12:00','${id(21)}','Wrong branch'),
 ('${T}','${id(24)}','${C}','${X}',current_date+1+time '13:00',current_date+1+time '14:00','${id(20)}','Wrong school');
`);
await db.exec(file('20261219010700_schools_guardian_attendance_calendar.sql'));
await db.exec(file('20261219011000_schools_guardian_timetable.sql'));
const {today,past,future}= (await db.query("select current_date::text today,(current_date-2)::text past,(current_date+1)::text future")).rows[0];
const actor=(user,role='authenticated')=>db.exec(`reset role;set test.uid='${user}';set role ${role}`);
const view=(child=A,day=null,school=S)=>db.query('select public.schools_guardian_timetable_day($1,$2,$3) as d',[school,child,day]).then(x=>x.rows[0].d);
const denied={code:'42501'};
await actor(P);
const old=await view(A,past);
assert.equal(old.date,past);assert.equal(old.today,today);assert.equal(old.time_zone,'Europe/London');
assert.equal(old.rolling_active,true);
assert.deepEqual(old.periods.map(x=>[x.subject_name,x.class_name,x.room]),[['English','Grade 8 A','A1']]);
assert.deepEqual(Object.keys(old.periods[0]).sort(),['begins_at','class_name','ends_at','room','subject_name']);
assert.equal((await view()).date,today);
assert.deepEqual((await view(A,future)).periods.map(x=>x.room),['A2']);
assert.deepEqual((await view(B,past)).periods.map(x=>x.subject_name),['English']);
await assert.rejects(view(F),denied);await assert.rejects(view(E),denied);await assert.rejects(view(A,null,T),denied);
await assert.rejects(view(A,'2000-01-01'),{code:'22023'});
await db.exec(`reset role;update public.school_rolling_timetables set active=false where branch_id='${id(20)}'`);
await actor(P);assert.equal((await view()).rolling_active,false);assert.deepEqual((await view(A,future)).periods,[]);
await db.exec(`reset role;delete from schools_private.guardians where student_id='${A}' and guardian_user_id='${P}'`);
await actor(P);await assert.rejects(view(),denied);
await actor(Q);await assert.rejects(view(),denied);
await actor(P,'anon');await assert.rejects(view(),denied);
await db.close();
console.log('PASS: linked child/school/branch scope, published rolling gate, verified history, factory response shape, revocation, and bounded dates.');
