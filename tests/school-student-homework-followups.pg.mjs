import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
const {PGlite}=await import(process.env.PGLITE_MODULE||'@electric-sql/pglite');
const db=new PGlite();
const id=n=>'20000000-0000-0000-0000-'+String(n).padStart(12,'0');
const [S,T,C,D,A,B,E,O,F,G,P,U,H,L,M,N,J,K,I,R,V,ORIGINAL,DRAFT,ONLINE,PHYSICAL,EXTENDED,REPUBLISHED,QUIZ,ENROLLED,TRANSFERRED,REVOKED,ELIGIBLE,NOSUBJECT]=Array.from({length:33},(_,i)=>id(i+1));
await db.exec(`
 create role anon;create role authenticated;create role service_role;
 create schema auth;create schema schools_private;
 grant usage on schema schools_private,auth to authenticated;
 create table auth.users(id uuid primary key);
 create function auth.uid() returns uuid language sql stable as $$select nullif(current_setting('test.uid',true),'')::uuid$$;
 create type public.school_role as enum ('student','parent','owner','principal','vice_principal','administrator','teacher');
 create table public.school_memberships(school_id uuid,user_id uuid,role public.school_role,active bool, primary key(school_id,user_id,role));
 create table public.school_classes(school_id uuid,id uuid,branch_id uuid,name text,academic_year text,primary key(school_id,id));
 create table public.school_students(school_id uuid,id uuid,class_id uuid,display_name text,user_id uuid,primary key(school_id,id));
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
 create table public.school_teacher_subjects(school_id uuid,class_id uuid,subject_id uuid,teacher_user_id uuid);
 create table public.school_assignments(school_id uuid,id uuid,class_id uuid,subject_id uuid,due_at timestamptz,published boolean,submission_type text,primary key(school_id,id));
 alter table public.school_assignments add column title text not null default 'Fixture task',add column instructions text not null default '';
 create table public.school_assignment_submissions(school_id uuid,assignment_id uuid,student_id uuid);
  insert into auth.users values ('${O}'),('${F}'),('${G}'),('${P}'),('${U}'),('${H}');
 insert into public.school_memberships values ('${S}','${O}','owner',true),('${S}','${F}','teacher',true),('${S}','${G}','teacher',true),('${S}','${P}','parent',true),('${S}','${U}','student',true),('${S}','${H}','teacher',false),('${T}','${G}','teacher',true);
 insert into public.school_classes values ('${S}','${C}','${A}','Class C','2026'),('${S}','${D}','${B}','Class D','2026'),('${T}','${C}','${E}','Class E','2026');
 insert into public.school_students values ('${S}','${A}','${C}','First pupil','${U}'),('${S}','${B}','${C}','Second pupil',null),('${S}','${E}','${D}','Different class',null),('${T}','${A}','${C}','Foreign pupil',null);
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
const migration=name=>db.exec(readFileSync(new URL('../supabase/migrations/'+name,import.meta.url),'utf8'));
await db.exec(`
 insert into auth.users values ('${ENROLLED}'),('${TRANSFERRED}'),('${REVOKED}'),('${ELIGIBLE}');
 insert into public.school_memberships values
   ('${S}','${TRANSFERRED}','student',true),('${S}','${REVOKED}','student',true),('${S}','${ELIGIBLE}','student',true);
 insert into public.school_students values
 ('${S}','${TRANSFERRED}','${C}','Moved pupil','${TRANSFERRED}'),
 ('${S}','${REVOKED}','${C}','Disabled pupil','${REVOKED}'),
 ('${S}','${ELIGIBLE}','${C}','Stayed eligible','${ELIGIBLE}');
 insert into public.school_teacher_subjects values ('${S}','${C}','${L}','${F}');
 insert into public.school_assignments(school_id,id,class_id,subject_id,due_at,published,submission_type) values
 ('${S}','${ORIGINAL}','${C}','${L}',clock_timestamp()+interval '30 seconds',true,'online');
`);
await migration('20261219171040_schools_student_followups.sql');
await migration('20261219171550_schools_homework_followup_evidence.sql');
const actor=(u,r='authenticated')=>db.exec(`reset role;set test.uid='${u}';set role ${r}`);
const call=(name,args)=>db.query('select public.schools_student_followup_'+name+'('+args.map((_,i)=>'$'+(i+1)).join(',')+') as v',args).then(r=>r.rows[0].v);
const read=()=>call('workspace',[S,C,null,0]);
const assign=(student=ELIGIBLE,owner=O)=>call('assign',[S,C,student,owner]);
const denied={code:'42501'};

await db.exec(`
 insert into public.school_assignments(school_id,id,class_id,subject_id,due_at,published,submission_type) select '${S}',p.id,'${C}',p.subject,clock_timestamp()+p.duration,p.published,p.mode
 from (values
 ('${DRAFT}'::uuid,'${L}'::uuid,interval '5 seconds',false,'online'),
 ('${ONLINE}','${L}',interval '5 seconds',true,'online'),
 ('${PHYSICAL}','${L}',interval '5 seconds',true,'physical'),
 ('${EXTENDED}','${L}',interval '5 seconds',true,'online'),
 ('${REPUBLISHED}','${L}',interval '5 seconds',true,'online'),
 ('${QUIZ}','${L}',interval '5 seconds',true,'quiz'),
 ('${NOSUBJECT}','${K}',interval '5 seconds',true,'online')
 ) p(id,subject,duration,published,mode);
 update public.school_assignments set published=false where id='${ORIGINAL}';
 update public.school_assignments set published=true where id='${ORIGINAL}';
 update public.school_assignments set published=true where id='${DRAFT}';
 update public.school_assignments set due_at=due_at+interval '1 hour' where id='${EXTENDED}';
 update public.school_assignments set published=false where id='${REPUBLISHED}';
 update public.school_assignments set published=true where id='${REPUBLISHED}';
 insert into public.school_memberships values ('${S}','${ENROLLED}','student',true);
 insert into public.school_students values ('${S}','${ENROLLED}','${C}','New pupil','${ENROLLED}');
 update public.school_students set class_id='${D}' where id='${TRANSFERRED}';
 update public.school_students set class_id='${C}' where id='${TRANSFERRED}';
 update public.school_memberships set active=false where user_id='${REVOKED}';
 update public.school_memberships set active=true where user_id='${REVOKED}';
 insert into public.school_assignment_submissions values
  ('${S}','${ONLINE}','${ELIGIBLE}'),('${S}','${ONLINE}','${A}'),('${S}','${NOSUBJECT}','${A}');
 update public.school_assignments set due_at=clock_timestamp()-interval '1 minute' where id='${ORIGINAL}';
`);
await actor(O); assert.equal((await read()).rows.length,1,'before deadlines only attendance flag');
await db.exec('reset role;select pg_sleep(5.1)');
await actor(O); let rows=(await read()).rows;
assert.deepEqual(rows.map(r=>[r.student_id,r.absent_days,r.missing_online_homework]),[[A,2,1],[ELIGIBLE,0,2]]);
assert.deepEqual(rows.find(r=>r.student_id===ELIGIBLE).assignable_user_ids,[O]);
await assert.rejects(assign(ENROLLED),{code:'22023'}); await assert.rejects(assign(TRANSFERRED),{code:'22023'});
await assert.rejects(assign(REVOKED),{code:'22023'});
await assert.rejects(assign(ELIGIBLE,F),denied);
await actor(F); rows=(await read()).rows;
assert.deepEqual(rows.map(r=>[r.student_id,r.missing_online_homework]),[[A,1],[ELIGIBLE,1]],'teacher only sees their subject');
const task=await assign(ELIGIBLE,F); assert.equal(task.assigned_to,F);
assert.equal((await read()).rows.find(r=>r.student_id===ELIGIBLE).followup.kind,'homework');
await db.exec(`reset role;insert into schools_private.teacher_panel_preferences values ('${S}','${F}',array['attendance']);`);
await actor(F); assert.deepEqual((await read()).rows.map(r=>r.student_id),[A]);
await assert.rejects(call('resolve',[S,task.id,'No longer entitled']),denied);
await db.exec(`reset role;delete from schools_private.teacher_panel_preferences where teacher_user_id='${F}'`);

await actor(O); assert.equal((await read()).rows.find(r=>r.student_id===ELIGIBLE).followup.kind,'homework');
await call('resolve',[S,task.id,'Review completed']);
const otherSubject=await assign();
assert.notEqual(otherSubject.id,task.id);
await call('resolve',[S,otherSubject.id,'Other subject reviewed']);
await assert.rejects(assign(),{code:'22023'});
await actor(P); await assert.rejects(read(),denied);
await actor(O);
await assert.rejects(db.query('select * from schools_private.student_homework_roster'),denied);
await db.exec(`reset role;insert into schools_private.teacher_panel_preferences values ('${S}','${F}',array['attendance']);`);
await actor(F); assert.deepEqual((await read()).rows.map(r=>r.missing_online_homework),[0]);
await db.close();
console.log('New online homework only: frozen eligible rosters, exclusions, deadline, submit, scoped teacher evidence, private case, and revoked access passed.');
