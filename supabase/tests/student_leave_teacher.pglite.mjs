import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
const {PGlite}=await import(process.env.PGLITE_MODULE||'@electric-sql/pglite');
const db=new PGlite();
const id=n=>'a3000000-0000-4000-8000-'+String(n).padStart(12,'0');
const [s,t,b,d,c,x,y,teacher,owner,p,q,r,a,e,f,j,anon]=Array.from({length:17},(_,i)=>id(i+1));
await db.exec(`
create schema auth;create schema schools_private;create role authenticated;create role anon;create role service_role;
create function auth.uid() returns uuid language sql stable as $$select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid$$;
create type public.school_role as enum('teacher','owner','administrator','student');
create table public.school_memberships(school_id uuid,user_id uuid,role public.school_role,active bool,primary key(school_id,user_id,role));
create table public.school_branches(school_id uuid,id uuid,name text);
create table public.school_classes(school_id uuid,id uuid,branch_id uuid);
create table public.school_teacher_subjects(school_id uuid,class_id uuid,teacher_user_id uuid);
create table public.school_students(school_id uuid,id uuid,class_id uuid,display_name text,user_id uuid);
create table schools_private.student_leave(school_id uuid,id uuid,student_id uuid,leave_day date,ends_on date,from_time time,status text,reason text,created_at timestamptz,reviewed_at timestamptz,reviewed_by uuid);
create table schools_private.allowed(school_id uuid,teacher uuid,active bool);
create table schools_private.events(school_id uuid,action text,request_id uuid);
create function schools_private.has_role(uuid, public.school_role[]) returns bool language sql stable as $$
 select exists(select from public.school_memberships where school_id=$1 and user_id=auth.uid() and role=any($2) and active)
$$;
create function schools_private.teacher_action_allowed(uuid,text) returns bool language sql stable as $$
 select $2='student_leave_decide' and schools_private.has_role($1,array['teacher']::public.school_role[]) and exists(select from schools_private.allowed where school_id=$1 and teacher=auth.uid() and active)
$$;
create function schools_private.lock_teacher_action_allowed(uuid,text) returns bool language sql volatile as $$
 select schools_private.teacher_action_allowed($1,$2)
$$;
create function schools_private.planning_zone(uuid) returns text language sql stable as $$select 'Europe/London'::text$$;
create function schools_private.student_leave_lock(uuid,uuid) returns void language sql volatile as $$select pg_advisory_xact_lock(hashtextextended($1::text||$2::text,6241))$$;
create function schools_private.log_write(uuid,text,uuid) returns void language sql as $$insert into schools_private.events values($1,$2,$3)$$;
insert into public.school_branches values ('${s}','${b}','B'),('${s}','${d}','D'),('${t}','${b}','B');
insert into public.school_classes values ('${s}','${c}','${b}'),('${s}','${x}','${d}'),('${t}','${y}','${b}');
insert into public.school_students values ('${s}','${p}','${c}','Linked',null),('${s}','${q}','${x}','Unlinked',null),('${t}','${r}','${y}','Outside school',null);
insert into public.school_memberships values ('${s}','${teacher}','teacher',true),('${s}','${owner}','owner',true);
insert into public.school_teacher_subjects values ('${s}','${c}','${teacher}');
insert into schools_private.allowed values ('${s}','${teacher}',false);
insert into schools_private.student_leave select school,id,pupil,current_date,current_date+2,time '12:00',status,'Note',now(),null,null
 from (values ('${s}'::uuid,'${a}'::uuid,'${p}'::uuid,'pending'),('${s}','${e}','${q}','pending'),('${t}','${f}','${r}','pending'),('${s}','${j}','${p}','approved')) q(school,id,pupil,status);
`);
const foundation=process.env.TEACHER_ACTION_FOUNDATION_SQL;
if (foundation) {
 await db.exec(`drop function schools_private.lock_teacher_action_allowed(uuid,text);
  drop function schools_private.teacher_action_allowed(uuid,text);`);
 await db.exec(readFileSync(foundation,'utf8'));
}
const setGrant=active=>db.exec(foundation
 ? (active
  ? `insert into schools_private.teacher_action_grants(school_id,teacher_user_id,action_key)
     values ('${s}','${teacher}','student_leave_decide') on conflict do nothing`
  : `delete from schools_private.teacher_action_grants where school_id='${s}' and teacher_user_id='${teacher}' and action_key='student_leave_decide'`)
 : `update schools_private.allowed set active=${active}`);
const target='../migrations/20261219010200_schools_teacher_student_leave.sql';
await db.exec(readFileSync(new URL(target,import.meta.url),'utf8'));
const claim=u=>db.exec(`set request.jwt.claim.sub='${u}'`);
const read=async(school=s,branch=null)=>(await db.query('select schools_private.student_leave_workspace($1,$2) v',[school,branch])).rows[0].v;
const review=async(school,request,decision='approved')=>(await db.query('select schools_private.review_student_leave($1,$2,$3) v',[school,request,decision])).rows[0].v;
const denied=e=>e.code==='42501';
await claim(teacher); await assert.rejects(read(),denied); await assert.rejects(review(s,a),denied);
await setGrant(true);
const workspace=await read();
assert.equal(workspace.can_review,true);assert.equal(workspace.can_request,false);
assert.deepEqual(workspace.requests.map(v=>v.id),[a]);
assert.deepEqual((await read(s,d)).requests,[]);assert.equal(workspace.requests[0].ends_on,new Date(Date.now()+2*864e5).toISOString().slice(0,10));
await assert.rejects(review(t,f),denied);await assert.rejects(review(s,e),denied);await assert.rejects(review(s,j),denied);
await db.exec('update public.school_memberships set active=false where role=\'teacher\'');
await assert.rejects(read(),denied);await assert.rejects(review(s,a),denied);
await db.exec('update public.school_memberships set active=true; delete from public.school_teacher_subjects');
await setGrant(true);await assert.rejects(review(s,a),denied);assert.deepEqual((await read()).requests,[]);
await db.exec(`insert into public.school_teacher_subjects values ('${s}','${c}','${teacher}')`);await setGrant(false);
await assert.rejects(review(s,a),denied);
await setGrant(true);
assert.equal((await review(s,a)).status,'approved');
assert.deepEqual((await read()).requests,[]);
assert.equal((await db.query('select reviewed_by from schools_private.student_leave where id=$1',[a])).rows[0].reviewed_by,teacher);
assert.equal((await db.query('select action from schools_private.events')).rows[0].action,'student_leave.approved');
await claim(owner);assert.equal((await read()).requests.length,3);
assert.equal((await review(s,e,'rejected')).status,'rejected');
await claim(anon);await assert.rejects(read(),denied);
await db.close();console.log('Teacher student leave scope and safe decisions passed.');
