import assert from 'node:assert/strict';
import fs from 'node:fs/promises';
import {PGlite} from '@electric-sql/pglite';
import {pgcrypto} from '@electric-sql/pglite/contrib/pgcrypto';
import {runSyntheticReceipt} from '../scripts/school-application-synthetic-receipts.mjs';
const id=n=>'10000000-0000-4000-8000-'+String(n).padStart(12,'0');
const [school,other,target,source]=[1,2,3,4].map(id),origin='https://stage.example.test';
const db=new PGlite({extensions:{pgcrypto}});
const rpc=async(name,args)=>(await db.query('select public.'+name+'('+args.map((_,i)=>'$'+(i+1)).join(',')+') as out',args)).rows[0]?.out;
try{
 await db.exec('create role anon;create role authenticated;create role service_role;create schema extensions;create extension pgcrypto schema extensions;create schema schools_private;create table schools(id uuid primary key,status text,slug text);');
 for(const name of ['20261219003400_schools_application_tracking_core','20261219013200_schools_application_receipt_outbox'])
  await db.exec(await fs.readFile(new URL('../supabase/migrations/'+name+'.sql',import.meta.url),'utf8'));
 await db.exec(await fs.readFile(new URL('../supabase/tests/fixtures/school_application_receipt_fixture.sql',import.meta.url),'utf8'));
 await db.query("insert into schools values($1,'active','synthetic-first'),($2,'active','synthetic-second')",[school,other]);
 await db.exec('set role service_role');
 const submit=async(email,src)=>{
  const initial=await rpc('schools_portal_request_link',[school,'admission',email,null,'guardian',target]);
  const session=await rpc('schools_portal_exchange',[school,initial.token]);
  return rpc('schools_portal_finalize',[school,'admission',session,src]);
 };
 await submit('guardian@example.invalid',source);
 const emitted=[];
 const run=(overrides={})=>runSyntheticReceipt({
  config:{enabled:true,mode:'synthetic',origin,schoolId:school},
  claim:tenant=>rpc('schools_claim_application_receipt',[tenant]),
  prepare:c=>rpc('schools_prepare_application_receipt_fixture',[c.schoolId,c.portalId,c.leaseId]),
  sendFixture:async msg=>{emitted.push(msg);return 'accepted';},
  finish:(c,outcome)=>rpc('schools_finish_application_receipt',[c.schoolId,c.portalId,c.leaseId,outcome]),...overrides
 });
 assert.deepEqual(await run({config:{enabled:false,mode:'synthetic',origin,schoolId:school}}),{status:'disabled'});
 assert.deepEqual(await run(),{status:'accepted'});
 assert.equal(emitted.length,1);
 assert.equal(emitted[0].to,'guardian@example.invalid');
 assert.match(emitted[0].reference,/^ADM-/);
 const token=new URL(emitted[0].url).hash.split('=')[1];
 assert.equal(await rpc('schools_portal_exchange',[other,token]),null);
 assert.match(await rpc('schools_portal_exchange',[school,token]),/^[a-f0-9]{64}$/);
 assert.equal(await rpc('schools_portal_exchange',[school,token]),null);
 assert.deepEqual(await run(),{status:'idle'});
 await submit('should-never-send@real-address.invalid',id(5));
 assert.deepEqual(await run(),{status:'permanent_rejection'});
 assert.equal(emitted.length,1);
 await submit('second@example.invalid',id(6));
 const leased=await rpc('schools_claim_application_receipt',[school]);
 assert.equal(await rpc('schools_prepare_application_receipt_fixture',[other,leased.portalId,leased.leaseId]),null);
 assert.ok(await rpc('schools_prepare_application_receipt_fixture',[school,leased.portalId,leased.leaseId]));
 assert.equal(await rpc('schools_prepare_application_receipt_fixture',[school,leased.portalId,leased.leaseId]),null);
 await db.exec('set role authenticated');
 await assert.rejects(rpc('schools_prepare_application_receipt_fixture',[school,leased.portalId,leased.leaseId]),/permission denied/);
 console.log('Pass: no mail transport, fixture receipt through leased outbox, one-use token, exact school, recipient allowlist, and repeated preparation denied.');
}finally{await db.close();}
