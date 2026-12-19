import {test} from 'node:test';
import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
const {PGlite}=await import(process.env.PGLITE_MODULE||'@electric-sql/pglite');
const ids=Object.fromEntries(['school','other','child','unverified','peer','guardian','stranger','class'].map((n,i)=>[n,'00000000-0000-4000-8000-'+String(i+1).padStart(12,'0')]));
const q=n=>"'"+ids[n]+"'";
test('verified active child only for each performance endpoint and minimal results',async()=>{
 const db=new PGlite(); try{
 await db.exec(`
 create role anon; create role authenticated; create role service_role;
 create schema auth; create schema schools_private;
 create function auth.uid() returns uuid language sql stable as $$select nullif(current_setting('app.fixture_actor',true),'')::uuid$$;
 create table schools_private.fixtures(school_id uuid, actor uuid, pupil uuid, class_id uuid, verified_at timestamptz, active bool);
 insert into schools_private.fixtures values (${q('school')},${q('guardian')},${q('child')},${q('class')},now(),true),
 (${q('school')},${q('guardian')},${q('unverified')},${q('class')},null,true),(${q('other')},${q('guardian')},${q('peer')},${q('class')},now(),false);
 create function schools_private.guardian_attendance_children(p_school_id uuid)
 returns table(child_id uuid,child_name text,class_id uuid) language sql stable set search_path='' as $$
 select f.pupil,'Fixture',f.class_id from schools_private.fixtures f
 where f.school_id=p_school_id and f.actor=auth.uid() and f.active and f.verified_at<=statement_timestamp() $$;
 create function schools_private.assessment_performance(uuid,uuid,uuid,int,int) returns jsonb language sql stable as $$
 select jsonb_build_array(jsonb_build_object('student_id',$3,'source','physical','title','Published assessment','student_name','do not leak','assessment_id','do not leak','marks',81,'max_marks',100,'passing_marks',70,'status','pass','class_name','Class','subject_name','Science','assessment_date','2026-01-01')) $$;
 create function schools_private.planning_zone(uuid) returns text language sql stable as $$ select 'UTC' $$;
 create function schools_private.attendance_summary_for_pupil(uuid,uuid,uuid,text,date) returns jsonb language sql stable as $$
 select jsonb_build_object('period',$4,'start_date','2026-01-01','end_date','2026-01-31','today','2026-01-29','present',5,'late',1,'absent',1,'attendance_percent',85.7,'trend','[]'::jsonb,'days',jsonb_build_array('not part of this panel')) $$;
 `);
 await db.exec(await readFile(new URL('../supabase/migrations/20261219012700_schools_guardian_child_performance.sql',import.meta.url),'utf8'));
 const become=async n=>db.exec(`reset role; set app.fixture_actor='${ids[n]}'; set role authenticated`);
 const assess=async(s='school',c='child',l=100,o=0)=>(await db.query('select public.schools_guardian_assessment_performance($1,$2,$3,$4) c',[ids[s],ids[c],l,o])).rows[0].c;
 const attend=async(s='school',c='child',p='month',a=null)=>(await db.query('select public.schools_guardian_performance_attendance($1,$2,$3,$4) c',[ids[s],ids[c],p,a])).rows[0].c;
 await become('guardian');
 const results=await assess();
 assert.equal(results.length,1); assert.equal(results[0].student_id,ids.child); assert.equal(results[0].marks,81);
 for(const key of ['passing_marks','student_name','assessment_id'])assert.equal(Object.hasOwn(results[0],key),false);
 for(const period of ['week','month','year'])assert.deepEqual(await attend('school','child',period),{period,start_date:'2026-01-01',end_date:'2026-01-31',today:'2026-01-29',present:5,late:1,absent:1,attendance_percent:85.7,trend:[]});
 for(const c of ['unverified','peer']) {await assert.rejects(assess('school',c),{code:'42501'});await assert.rejects(attend('school',c),{code:'42501'});}
 await assert.rejects(assess('other','peer'),{code:'42501'});await assert.rejects(attend('other','peer'),{code:'42501'});
 await assert.rejects(assess('school','child',101),{code:'22023'});await assert.rejects(assess('school','child',10,10001),{code:'22023'});
 await assert.rejects(attend('school','child','day'),{code:'22023'});await assert.rejects(attend('school','child','year','infinity'),{code:'22023'});
 await become('stranger');await assert.rejects(assess(),{code:'42501'}); await assert.rejects(attend(),{code:'42501'});
 await db.exec('reset role;set role anon');await assert.rejects(assess(),{code:'42501'});
 }finally{await db.close();}
});
