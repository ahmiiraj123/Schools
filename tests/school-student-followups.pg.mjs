import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
const {PGlite}=await import(process.env.PGLITE_MODULE||'@electric-sql/pglite');
const db=new PGlite();
const id=n=>'20000000-0000-0000-0000-'+String(n).padStart(12,'0');
const [S,T,C,D,A,B,E,O,F,G,P,U,H,L,M,N,J,K,I,R,V]=Array.from({length:21},(_,i)=>id(i+1));
await db.exec(`
 create role anon;create role authenticated;create role service_role;
 create schema auth;create schema schools_private;
 grant usage on schema schools_private,auth to authenticated;
 create table auth.users(id uuid primary key);
 create function auth.uid() returns uuid language sql stable as $$select nullif(current_setting('test.uid',true),'')::uuid$$;
 create type public.school_role as enum ('student','parent','owner','principal','vice_principal','administrator','teacher');
 create table public.school_memberships(school_id uuid,user_id uuid,role public.school_role,active bool, primary key(school_id,user_id,role));
 create table public.school_classes(school_id uuid,id uuid,branch_id uuid,name text,academic_year text,primary key(school_id,id));
 create table public.school_students(school_id uuid,id uuid,class_id uuid,display_name text,primary key(school_id,id));
 create table public.school_staff_directory(school_id uuid,user_id uuid,display_name text);
 create function schools_private.has_role(t uuid,roles public.school_role[]) returns boolean language sql stable security definer set search_path='' as $$select exists(select from public.school_memberships m where m.school_id=t and m.user_id=auth.uid() and m.active and m.role=any(roles))$$;
 create function schools_private.planning_zone(t uuid) returns text language sql stable as $$select 'Europe/London'$$;
 create table schools_private.current_teacher_classes(school_id uuid,class_id uuid,teacher_user_id uuid);
 create table schools_private.teacher_panel_preferences(school_id uuid,teacher_user_id uuid,panels text[]);
 create table public.school_lessons(school_id uuid,id uuid,class_id uuid,begins_at timestamptz,ends_at timestamptz);
 create table schools_private.lesson_attendance_publications(school_id uuid,lesson_id uuid,published_at timestamptz,pupil_ids uuid[]);
 create table schools_private.lesson_attendance(school_id uuid,lesson_id uuid,student_id uuid,status text,teacher_draft bool);
 create table schools_private.test_overrides(school_id uuid,lesson_id uuid,student_id uuid,status text);
 create function schools_private.visible_register_status(s uuid,l uuid,p uuid,b timestamptz,status text,teacher_draft bool,published_at timestamptz)
 returns text language sql stable as $$select coalesce((select o.status from schools_private.test_overrides o where o.school_id=s and o.lesson_id=l and o.student_id=p),status)$$;
 create table schools_private.audit_log(school_id uuid,actor_id uuid,action text,target_id uuid);
 insert into auth.users values ('${O}'),('${F}'),('${G}'),('${P}'),('${U}'),('${H}');
 insert into public.school_memberships values ('${S}','${O}','owner',true),('${S}','${F}','teacher',true),('${S}','${G}','teacher',true),('${S}','${P}','parent',true),('${S}','${U}','student',true),('${S}','${H}','teacher',false),('${T}','${G}','teacher',true);
 insert into public.school_classes values ('${S}','${C}','${A}','Class C','2026'),('${S}','${D}','${B}','Class D','2026'),('${T}','${C}','${E}','Class E','2026');
 insert into public.school_students values ('${S}','${A}','${C}','First pupil'),('${S}','${B}','${C}','Second pupil'),('${S}','${E}','${D}','Different class'),('${T}','${A}','${C}','Foreign pupil');
 insert into public.school_staff_directory values ('${S}','${F}','Teacher F'),('${S}','${G}','Teacher G'),('${S}','${H}','Inactive');
 insert into schools_private.current_teacher_classes values ('${S}','${C}','${F}'),('${S}','${C}','${H}'),('${S}','${D}','${G}'),('${T}','${C}','${G}');
 insert into public.school_lessons values
 ('${S}','${L}','${C}',now()-interval '1 day',now()-interval '23 hours'),
 ('${S}','${M}','${C}',now()-interval '2 days',now()-interval '47 hours'),
 ('${S}','${N}','${C}',now()-interval '49 hours',now()-interval '48 hours'),
 ('${S}','${J}','${C}',now()-interval '4 days',now()-interval '95 hours'),
 ('${S}','${K}','${C}',now()-interval '5 days',now()-interval '119 hours'),
 ('${S}','${I}','${C}',now()+interval '1 day',now()+interval '25 hours'),
 ('${S}','${R}','${C}',now()-interval '36 days',now()-interval '35 days');
 insert into schools_private.lesson_attendance_publications values
 ('${S}','${L}',now(),array['${A}','${B}']::uuid[]),('${S}','${M}',now(),array['${A}','${B}']::uuid[]),
 ('${S}','${K}',now(),array['${A}']::uuid[]),('${S}','${I}',now(),array['${A}','${B}']::uuid[]),('${S}','${R}',now(),array['${A}','${B}']::uuid[]);
 insert into schools_private.lesson_attendance values
 ('${S}','${L}','${A}','absent',true),('${S}','${M}','${A}','absent',true),
 ('${S}','${M}','${B}','absent',false),('${S}','${J}','${B}','absent',true),('${S}','${K}','${B}','absent',false),
 ('${S}','${I}','${B}','absent',false),('${S}','${R}','${B}','absent',false);
`);
await db.exec(readFileSync(new URL('../supabase/migrations/20261219171040_schools_student_followups.sql',import.meta.url),'utf8'));
const actor=(u,r='authenticated')=>db.exec(`reset role;set test.uid='${u}';set role ${r}`);
const call=(name,args)=>db.query('select public.schools_student_followup_'+name+'('+args.map((_,i)=>'$'+(i+1)).join(',')+') as v',args).then(r=>r.rows[0].v);
const read=(school=S,cls=C,offset=0)=>call('workspace',[school,cls,null,offset]);
const assign=(student=A,owner=F,cls=C)=>call('assign',[S,cls,student,owner]);
const resolve=(followupId,outcome)=>call('resolve',[S,followupId,outcome]);
const denied={code:'42501'};
await actor(F);
assert.deepEqual((await read()).rows.map(x=>[x.student_id,x.absent_days]),[[A,2]]);
await assert.rejects(read(S,D),denied);
await assert.rejects(read(T,C),denied);
await assert.rejects(assign(A,G),denied);
await assert.rejects(assign(B),{code:'22023'});
await assert.rejects(db.query('select * from schools_private.student_followups'),denied);
await actor(O);
assert.deepEqual((await read()).assignees.map(x=>x.user_id),[O,F]);
await assert.rejects(assign(A,H),denied);
await assert.rejects(assign(A,G),denied);
const created=await assign();
assert.equal(created.assigned_to,F);
assert.equal((await read()).rows[0].followup.id,created.id);
await assert.rejects(assign(),{code:'23505'});
await actor(G); await assert.rejects(resolve(created.id,'Wrong class'),denied);
await actor(F); await assert.rejects(resolve(created.id,' '),{code:'22023'});
await resolve(created.id,'Attendance discussed with school team.');
assert.equal((await read()).rows[0].followup.status,'resolved');
assert.equal((await read()).rows[0].followup.outcome,'Attendance discussed with school team.');
await assert.rejects(assign(),{code:'22023'});
await db.exec(`reset role;insert into schools_private.teacher_panel_preferences values ('${S}','${F}',array['learning']);`);
await actor(F); await assert.rejects(read(),denied); await assert.rejects(assign(),denied);
await actor(O); assert.deepEqual((await read()).assignees.map(x=>x.user_id),[O]); await assert.rejects(assign(),denied);
await actor(P); await assert.rejects(read(),denied); await assert.rejects(assign(),denied);
await actor(U); await assert.rejects(read(),denied); await assert.rejects(resolve(created.id,'Not accessible'),denied);
await actor(O,'anon'); await assert.rejects(read(),denied);
await db.exec(`reset role;insert into schools_private.test_overrides values ('${S}','${L}','${A}','excused');update public.school_memberships set active=false where user_id='${F}';`);
await actor(F); await assert.rejects(read(),denied);
await actor(O); assert.equal((await read()).rows[0].absent_days,1);
await db.close();
console.log('Student follow-ups: sealed roster and date evidence; scoped assignment; private outcome; family, anonymous, cross-tenant and disabled access denied.');
