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
 create type public.school_role as enum ('student','parent','owner','administrator');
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
 create table auth.users(id uuid primary key);
 insert into auth.users values ('${P}'),('${Q}'),('${U}'),('${id(30)}');
 insert into public.school_memberships values ('${S}','${id(30)}','owner',true);
 create table public.school_classes(school_id uuid,id uuid,branch_id uuid,name text);
 create table public.school_branches(school_id uuid,id uuid,name text);
 create function schools_private.lock_teacher_action_allowed(t uuid,k text) returns boolean language sql as $$select false$$;
 create function schools_private.log_write(t uuid,k text,id uuid) returns void language plpgsql as $$begin return;end$$;
 alter table public.school_students add primary key(school_id,id);
`);
const original=file('20261216232500_schools_student_leave.sql');
await db.exec(original.slice(original.indexOf('create table schools_private.student_leave'),original.indexOf('-- Coordinate actual marks')));
await db.exec(file('20261217005000_schools_student_leave_ranges.sql'));
await db.exec(file('20261219010700_schools_guardian_attendance_calendar.sql'));
const review=file('20261219010200_schools_teacher_student_leave.sql');
await db.exec(review.slice(review.indexOf('create or replace function schools_private.review_student_leave'),review.lastIndexOf('commit;')));
await db.exec(original.slice(original.indexOf('create function public.schools_review_student_leave'),original.indexOf('revoke all on function public.schools_student_leave_workspace')));
await db.exec(`revoke all on function public.schools_review_student_leave(uuid,uuid,text) from public,anon;
 grant execute on function public.schools_review_student_leave(uuid,uuid,text),schools_private.review_student_leave(uuid,uuid,text) to authenticated;`);
await db.exec(file('20261219011400_schools_guardian_leave_requests.sql'));
await db.exec(file('20261219012400_schools_guardian_batch_leave.sql'));
const dates=(await db.query("select current_date::text today,(current_date+1)::text day1,(current_date+2)::text day2,(current_date+3)::text day3,(current_date-1)::text yesterday")).rows[0];
const actor=(user,role='authenticated')=>db.exec(`reset role;set test.uid='${user}';set role ${role}`);
const req=(child=A,from=dates.day1,to=dates.day2,clock=null,school=S,reason='Family reason')=>
 db.query('select public.schools_request_guardian_leave_range($1,$2,$3,$4,$5,$6) as d',[school,child,from,to,clock,reason]).then(x=>x.rows[0].d);
const list=(child=A,school=S)=>db.query('select public.schools_guardian_leave_workspace($1,$2) as d',[school,child]).then(x=>x.rows[0].d);
const approve=id=>db.query("select public.schools_review_student_leave($1,$2,'approved') as d",[S,id]).then(x=>x.rows[0].d);
const denied={code:'42501'},invalid={code:'22023'};
await actor(P);
assert.deepEqual((await list()).requests,[]);
assert.equal((await list()).time_zone,'Europe/London');
for(const child of [F,E]){await assert.rejects(list(child),denied);await assert.rejects(req(child),denied);}
await assert.rejects(req(A,dates.day1,dates.day2,null,T),denied);
await assert.rejects(req(A,dates.yesterday,dates.day1),invalid);
await assert.rejects(req(A,dates.day2,dates.day1),invalid);
await assert.rejects(req(A,dates.today,dates.today),invalid);
await assert.rejects(req(A,dates.day1,dates.day1,'10:00'),invalid);
const enrollment=await req();
assert.equal(enrollment.status,'pending');assert.equal(enrollment.ends_on,dates.day2);
assert.equal((await list()).requests[0].reason,undefined);
assert.deepEqual((await list(B)).requests,[]);
await assert.rejects(req(A,dates.day2,dates.day3),{code:'23505'});
await assert.rejects(approve(enrollment.id),denied);
await assert.rejects(db.query('update public.school_attendance set status=$1',['excused']),denied);
await assert.rejects(db.query('select * from schools_private.student_leave'),denied);
const sameDay=await req(B,dates.today,dates.today,'11:00');
assert.equal(sameDay.status,'pending');
assert.equal((await list(B)).requests[0].from_time,'11:00:00');
await actor(U);
await assert.rejects(db.query('select public.schools_request_student_leave_range($1,$2,$3,null,null)',[S,dates.day1,dates.day1]),{code:'23505'});
await assert.rejects(req(),denied);
await actor(id(30));assert.equal((await approve(enrollment.id)).status,'approved');
await actor(P);assert.equal((await list()).requests[0].status,'approved');
const row=(await (async()=>{await db.exec('reset role');return db.query('select requested_by::text, status from schools_private.student_leave where id=$1',[enrollment.id]);})()).rows[0];
assert.deepEqual(row,{requested_by:P,status:'approved'});
const batch=(ids,from=dates.day3,to=dates.day3,clock=null,school=S)=>db.query(
 'select public.schools_request_guardian_leave_batch($1,$2,$3,$4,$5,$6) d',[school,ids,from,to,clock,'Shared family reason']).then(x=>x.rows[0].d);
await actor(P);
for(const ids of [[],[A,A],[A,null],Array(21).fill(A)])await assert.rejects(batch(ids),invalid);
await assert.rejects(batch([F,A]),denied);
assert.equal((await list(A)).requests.length,1,'a valid first child must roll back on unverified second child');
await assert.rejects(batch([E,A]),denied);
await assert.rejects(batch([A],dates.day3,dates.day3,null,T),denied);
await assert.rejects(batch([A,B],dates.today,dates.today),invalid);
await req(B,dates.day3,dates.day3);
await assert.rejects(batch([B,A]),{code:'23505'});
assert.equal((await list(A)).requests.length,1,'first insert must roll back when a later UUID overlaps');
const day4=(await db.query("select (current_date+4)::text d")).rows[0].d;
const multi=await batch([B,A],day4,day4);
assert.deepEqual(multi.requests.map(r=>[r.student_id,r.status]),[[A,'pending'],[B,'pending']]);
await assert.rejects(approve(multi.requests[0].id),denied);
await actor(id(30));
assert.equal((await approve(multi.requests[0].id)).status,'approved');
await actor(P);
assert.equal((await list(A)).requests.find(r=>r.id===multi.requests[0].id).status,'approved');
assert.equal((await list(B)).requests.find(r=>r.id===multi.requests[1].id).status,'pending');
await actor(P,'anon');await assert.rejects(batch([B]),denied);
await db.exec('reset role');
await db.exec(`delete from schools_private.guardians where student_id='${A}' and guardian_user_id='${P}'`);
await actor(P);await assert.rejects(list(),denied);await assert.rejects(req(),denied);
await actor(Q);await assert.rejects(req(),denied);
await actor(P,'anon');await assert.rejects(req(B),denied);await assert.rejects(list(B),denied);
await db.close();
console.log('PASS: Guardian request reaches existing pending/approval queue, same date/time/overlap rules, Parent cannot approve/write attendance, and strict link revocation.');
