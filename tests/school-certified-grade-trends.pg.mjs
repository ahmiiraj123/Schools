import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
const {PGlite}=await import(process.env.PGLITE_MODULE||'@electric-sql/pglite');
const db=new PGlite();
const id=n=>'30000000-0000-0000-0000-'+String(n).padStart(12,'0');
const [S,T,C,D,B,X,Y,O,F,G,P,U,A,E,H,N,L,M,Q,R,Z,W,I,PRIN]=Array.from({length:24},(_,i)=>id(i+1));
await db.exec(`
 create role anon;create role authenticated;create role service_role;
 create schema auth;create schema schools_private;
 grant usage on schema auth,schools_private to authenticated;
 create table auth.users(id uuid primary key);
 create function auth.uid() returns uuid language sql stable as $$select nullif(current_setting('test.uid',true),'')::uuid$$;
 create type public.school_role as enum ('student','parent','owner','principal','vice_principal','administrator','teacher');
 create table public.school_memberships(school_id uuid,user_id uuid,role public.school_role,active bool,primary key(school_id,user_id,role));
 create function schools_private.has_role(t uuid,roles public.school_role[]) returns boolean language sql stable security definer set search_path='' as $$select exists(select from public.school_memberships m where m.school_id=t and m.user_id=auth.uid() and m.active and m.role=any(roles))$$;
 create table public.school_classes(school_id uuid,id uuid,branch_id uuid,name text,academic_year text,primary key(school_id,id));
 create table public.school_subjects(school_id uuid,id uuid,name text,primary key(school_id,id));
 create table public.school_students(school_id uuid,id uuid,class_id uuid,display_name text,primary key(school_id,id));
 create table public.school_exams(school_id uuid,id uuid,class_id uuid,subject_id uuid,name text,scheduled_at timestamptz,published bool,results_published_at timestamptz,primary key(school_id,id));
 create table public.school_exam_result_reviews(school_id uuid,paper_id uuid,state text);
 create table public.school_exam_results(school_id uuid,exam_id uuid,class_id uuid,student_id uuid,score_percent numeric,primary key(school_id,exam_id,student_id));
 create table public.school_teacher_subjects(school_id uuid,class_id uuid,subject_id uuid,teacher_user_id uuid);
 create table schools_private.teacher_panel_preferences(school_id uuid,teacher_user_id uuid,panels text[]);
 create function schools_private.planning_zone(t uuid) returns text language sql stable as $$select 'UTC'$$;
 create table schools_private.audit_log(school_id uuid,actor_id uuid,action text,target_id uuid);
 insert into auth.users values ('${O}'),('${F}'),('${G}'),('${P}'),('${U}'),('${PRIN}');
 insert into public.school_memberships values
 ('${S}','${O}','owner',true),('${S}','${F}','teacher',true),('${S}','${G}','teacher',true),('${S}','${P}','parent',true),('${S}','${U}','student',true),('${S}','${PRIN}','principal',true);
 insert into public.school_classes values ('${S}','${C}','${B}','Grade Eight','2026'),('${S}','${D}','${B}','Grade Nine','2026'),('${T}','${C}','${B}','Other School','2026');
 insert into public.school_subjects values ('${S}','${X}','Mathematics'),('${S}','${Y}','Science'),('${T}','${X}','Maths');
 insert into public.school_teacher_subjects values ('${S}','${C}','${X}','${F}'),('${S}','${C}','${Y}','${G}');
 insert into public.school_students values ('${S}','${A}','${C}','Alex Flag'),('${S}','${E}','${C}','Erl One Drop'),('${S}','${H}','${C}','Hal Missing'),('${S}','${N}','${C}','Noor Zero'),('${S}','${R}','${C}','Zed Flag');
 insert into public.school_exams values
 ('${S}','${L}','${C}','${X}','Paper 1',now()-interval '33 days',true,now()-interval '30 days'),
 ('${S}','${M}','${C}','${X}','Paper 2',now()-interval '20 days',true,now()-interval '18 days'),
 ('${S}','${Q}','${C}','${X}','Paper 3',now()-interval '7 days',true,now()-interval '2 days'),
 ('${S}','${Z}','${C}','${Y}','Different subject',now()-interval '3 days',true,now()-interval '2 days'),
 ('${S}','${W}','${C}','${X}','Draft',now()-interval '7 days',false,null),
 ('${S}','${I}','${C}','${X}','Another paper on the same school day',(now() at time zone 'UTC')::date-7+time '01:00',true,now()-interval '2 days');
 insert into public.school_exam_result_reviews values ('${S}','${L}','approved'),('${S}','${W}','pending');
 insert into public.school_exam_results values
 ('${S}','${L}','${C}','${A}',80),('${S}','${M}','${C}','${A}',75),('${S}','${Q}','${C}','${A}',65),
 ('${S}','${L}','${C}','${E}',90),('${S}','${M}','${C}','${E}',90),('${S}','${Q}','${C}','${E}',40),
 ('${S}','${L}','${C}','${H}',80),('${S}','${Q}','${C}','${H}',50),
 ('${S}','${L}','${C}','${N}',90),('${S}','${M}','${C}','${N}',70),('${S}','${Q}','${C}','${N}',0),
 ('${S}','${L}','${C}','${R}',85),('${S}','${M}','${C}','${R}',60),('${S}','${Q}','${C}','${R}',35),('${S}','${I}','${C}','${R}',35);
`);
await db.exec(readFileSync(new URL('../supabase/migrations/20261219172030_schools_certified_grade_trends.sql',import.meta.url),'utf8'));
const actor=(u,r='authenticated')=>db.exec(`reset role;set test.uid='${u}';set role ${r}`);
const call=(name,args)=>db.query('select public.schools_grade_trend_'+name+'('+args.map((_,i)=>'$'+(i+1)).join(',')+') as v',args).then(r=>r.rows[0].v);
const workspace=(subject=X)=>call('workspace',[S,C,subject,B]);
const certify=(papers=[L,M,Q],agreed=true)=>call('certify',[S,C,X,'Autumn Maths','Rubric A',papers,agreed]);
const preview=(series,school=S)=>call('preview',[school,series,B,0]);
const denied={code:'42501'};
await actor(O);
assert.deepEqual((await workspace()).series,[],'No legacy grouping');
assert.deepEqual(new Set((await workspace()).papers.map(p=>p.id)),new Set([Q,I,M,L]));
await assert.rejects(certify([L,M,Q],false),{code:'22023'});
for(const papers of [[L,M],[L,L,M],[L,M,W],[L,M,Z],[Q,M,I]])await assert.rejects(certify(papers),{code:'22023'});
const first=await certify();
const view=await preview(first.id);
assert.equal(view.threshold,15);
assert.equal(view.complete_students,3);
assert.deepEqual(view.rows.map(p=>[p.student_id,p.scores]),[[A,[80,75,65]],[R,[85,60,35]]],'Alphabetical, no cross or missing series');
await assert.rejects(certify(),{code:'23505'});
await assert.rejects(call('certify',[S,C,X,'Duplicate papers','Another rubric',[L,M,I],true]),{code:'23505'});
await actor(F);
assert.deepEqual((await workspace()).papers,[]);
assert.deepEqual((await preview(first.id)).rows.map(p=>p.student_id),[A,R]);
await assert.rejects(certify(),denied);
await assert.rejects(preview(first.id,T),denied);
await actor(G);await assert.rejects(preview(first.id),denied);
await actor(PRIN);assert.equal((await workspace()).can_certify,false);
assert.equal((await preview(first.id)).rows.length,2);await assert.rejects(certify(),denied);
await assert.rejects(call('disable',[S,first.id]),denied);
await actor(P);await assert.rejects(workspace(),denied);await assert.rejects(preview(first.id),denied);
await actor(U);await assert.rejects(preview(first.id),denied);
await actor(O,'anon');await assert.rejects(preview(first.id),denied);
await db.exec(`reset role;insert into schools_private.teacher_panel_preferences values ('${S}','${F}',array['attendance']);`);
await actor(F);await assert.rejects(preview(first.id),denied);
await db.exec(`reset role;update public.school_exam_results set score_percent=77 where school_id='${S}' and exam_id='${Q}' and student_id='${A}';`);
await actor(O);assert.deepEqual((await preview(first.id)).rows.map(p=>p.student_id),[R],'Official corrections are reflected');
await db.exec(`reset role;update public.school_exams set published=false where school_id='${S}' and id='${Q}';`);
await actor(O);
assert.equal((await preview(first.id)).state,'papers_changed');
await assert.rejects(db.query('select * from schools_private.grade_trend_series'),denied);
await call('disable',[S,first.id]);
await assert.rejects(preview(first.id),denied);
assert.deepEqual((await workspace()).series,[]);
await db.close();
console.log('Certified trend opt-in, published proof, comparable series constraints, two drops, 15 points, missing/zero exclusion and scoped privacy passed.');
