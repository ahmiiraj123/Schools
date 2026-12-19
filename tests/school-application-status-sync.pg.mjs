import assert from 'node:assert/strict';
import fs from 'node:fs/promises';
import {PGlite} from '@electric-sql/pglite';
import {pgcrypto} from '@electric-sql/pglite/contrib/pgcrypto';

const id=n=>'10000000-0000-4000-8000-'+String(n).padStart(12,'0');
const [school,other,target,admission,source,job]=[1,2,3,4,5,6].map(id);
const db=new PGlite({extensions:{pgcrypto}});
const rpc=async(name,args)=> (await db.query('select public.'+name+'('+args.map((_,i)=>'$'+(i+1)).join(',')+') as out',args)).rows[0]?.out;
try{
 await db.exec('create role anon;create role authenticated;create role service_role;create schema extensions;create extension pgcrypto schema extensions;create schema schools_private;');
 await db.exec('create table schools(id uuid primary key,status text);create table school_admissions(id uuid,school_id uuid,stage text);create table schools_private.verified_admission_intake(school_id uuid,reference uuid,admission_id uuid,completed_at timestamptz);create table schools_private.recruitment_applications(id uuid,school_id uuid,status text,portal_intake_id uuid);');
 for(const migration of ['20261219003400_schools_application_tracking_core.sql','20261219013200_schools_application_receipt_outbox.sql','20261219170000_schools_application_status_sync.sql'])
  await db.exec(await fs.readFile(new URL('../supabase/migrations/'+migration,import.meta.url),'utf8'));
 await db.query("insert into schools values($1,'active'),($2,'active')",[school,other]);
 await db.query("insert into school_admissions values($1,$2,'applied'),($1,$3,'applied')",[admission,school,other]);
 await db.query("insert into schools_private.verified_admission_intake values($1,$2,$3,now())",[school,source,admission]);
 const start=async(kind,email)=>{
  const link=await rpc('schools_portal_request_link',[school,kind,email,null,kind==='admission'?'guardian':'self',target]);
  return rpc('schools_portal_exchange',[school,link.token]);
 };
 await db.exec('set role service_role');
 const sa=await start('admission','guardian@sample.invalid'),sj=await start('job','candidate@sample.invalid');
 const context=(session)=>rpc('schools_portal_session_context',[session,null,school]);
 const jobIntake=(await context(sj)).intake_id;
 await db.exec('reset role');
 await db.query("insert into schools_private.recruitment_applications values($1,$2,'received',$3)",[job,school,jobIntake]);
 await db.exec('set role service_role');
 await rpc('schools_portal_finalize',[school,'admission',sa,source]);await rpc('schools_portal_finalize',[school,'job',sj,job]);
 assert.equal((await context(sa)).stage,'submitted');assert.equal((await context(sj)).stage,'received');
 await db.exec('reset role');
 await db.query("update school_admissions set stage='interview' where school_id=$1",[other]);
 assert.equal((await context(sa)).stage,'submitted');
 await db.query("update school_admissions set stage='approved' where school_id=$1",[school]);
 await db.query("update schools_private.recruitment_applications set status='interview' where school_id=$1",[school]);
 assert.equal((await context(sa)).stage,'accepted');assert.equal((await context(sj)).stage,'interview');
 await db.query("update school_admissions set stage='enrolled' where school_id=$1",[school]);
 assert.equal(await context(sa),null);
 await db.query("update schools set status='suspended' where id=$1",[school]);
 assert.equal(await context(sj),null);
 await db.exec('set role authenticated');
 await assert.rejects(rpc('schools_portal_session_context',[sj,null,school]),/permission denied/);
 console.log('Pass: admissions/jobs stages mirror authorized domain state, cross-school updates do not affect the applicant, enrollment closes tracking, and school suspension fails closed.');
}finally{await db.close();}
