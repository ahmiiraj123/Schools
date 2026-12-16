import test from 'node:test';
import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {createResultCardHandler} from '../supabase/functions/schools-admission-result-cards/handler.mjs';
const origin='https://schools-workspace-live.pages.dev',base='https://fixture.supabase.co', owner='40000000-0000-0000-0000-000000000001',
 schoolId='10000000-0000-0000-0000-000000000001',applicationId='30000000-0000-0000-0000-000000000001',branch='20000000-0000-0000-0000-000000000001',object='50000000-0000-0000-0000-000000000001';
const ownerBearer='Bearer fixture.actor.token',serverBearer='Bearer fixture.service.key';
const settings={supabaseUrl:base,anonKey:'fixture-anon',serviceKey:'fixture.service.key',enabled:true};
const fixture=Buffer.from('%PDF-1.4\n% Synthetic fixture only\n%%EOF\n');
const hash=createHash('sha256').update(fixture).digest('hex');
const req=(action,{from=origin,authorization=ownerBearer,extra={}}={})=>new Request(base+'/functions/v1/schools-admission-result-cards',{
 method:'POST',headers:{origin:from,authorization,'content-type':'application/json'},body:JSON.stringify({action,schoolId,applicationId,...extra}),
});
const upload=(bytes=fixture,type='application/pdf')=>{
 const form=new FormData();form.append('action','upload');form.append('schoolId',schoolId);form.append('applicationId',applicationId);
 form.append('file',new Blob([bytes],{type}),'synthetic-original-name.pdf');
 return new Request(base+'/functions/v1/schools-admission-result-cards',{method:'POST',headers:{origin,authorization:ownerBearer},body:form});
};
test('rejects unexpected origin, service credentials, malformed PDFs, uploads above 5 MiB, and metadata injection',async()=>{
 const handler=createResultCardHandler({...settings,fetcher:()=>{throw Error('Unexpected fetch');}});
 assert.equal((await handler(req('status',{from:origin+'.invalid'}))).status,403);
 assert.equal((await handler(req('status',{authorization:serverBearer}))).status,401);
 assert.equal((await handler(req('status',{extra:{branch_id:branch}}))).status,400);
 assert.equal((await handler(upload(Buffer.from('this is not a recognized PDF')))).status,400);
 assert.equal((await handler(upload(fixture,'image/png'))).status,400);
 assert.equal((await handler(upload(Buffer.alloc(5*1024*1024+1)))).status,413);
});
test('off by default and scoped status remains redacted',async()=>{
 const handler=createResultCardHandler({...settings,enabled:false,fetcher:async(_url,opt)=>{
   assert.equal(opt.headers.authorization,ownerBearer);return Response.json({enabled:true,stored:true,object_id:object});
 }});
 assert.equal((await handler(upload())).status,503);
 assert.equal((await handler(req('download'))).status,503);
 assert.deepEqual(await (await handler(req('status'))).json(),{enabled:false,stored:false});
});
test('stores only a new private random object and checks storage finalization',async()=>{
 const calls=[];
 const handler=createResultCardHandler({...settings,fetcher:async(url,opt)=>{
   const path=new URL(url).pathname;calls.push(path);
   assert.equal(opt.redirect,'error');
   if(path.endsWith('_gate')){
     assert.equal(opt.headers.authorization,ownerBearer);
     return Response.json({authorized:true,actor_id:owner,branch_id:branch});
   }
   assert.equal(opt.headers.authorization,serverBearer);
   if(path.endsWith('_reserve')){
     assert.deepEqual(JSON.parse(opt.body),{p_school_id:schoolId,p_application_id:applicationId,p_actor_id:owner,p_branch_id:branch,p_bytes:fixture.byteLength,p_sha256:hash});
     return Response.json({code:'reserved',object_id:object});
   }
   if(path.endsWith('_finish')){
     assert.equal(JSON.parse(opt.body).p_object_id,object);return Response.json(true);
   }
   assert.equal(path,'/storage/v1/object/schools-admission-result-cards/'+schoolId+'/'+object+'.pdf');
   assert.equal(opt.headers['x-upsert'],'false');assert.equal(opt.headers['content-type'],'application/pdf');
   assert.deepEqual(Buffer.from(opt.body),fixture);return Response.json({});
 }});
 const saved=await handler(upload());
 assert.equal(saved.status,201);assert.deepEqual(await saved.json(),{stored:true,sizeBytes:fixture.byteLength});
 assert.equal(calls.length,4);
});
test('authorized report is attachment-only; changed branch and altered stored bytes are denied',async()=>{
 for(const variant of ['allowed','changed','corrupt']){
  let gateCalls=0;
  const handler=createResultCardHandler({...settings,fetcher:async(url,opt)=>{
   if(url.endsWith('_gate')){
     assert.equal(opt.headers.authorization,ownerBearer);gateCalls++;
     return Response.json({authorized:true,actor_id:owner,branch_id:variant==='changed'&&gateCalls===2?object:branch});
   }
   assert.equal(opt.headers.authorization,serverBearer);
   if(url.endsWith('_download_meta'))return Response.json({object_id:object,file_bytes:fixture.byteLength,sha256:hash});
   assert.ok(url.includes('/object/authenticated/'));
   return new Response(variant==='corrupt'?Buffer.alloc(fixture.byteLength):fixture,{headers:{'content-type':'application/pdf'}});
  }});
  const outcome=await handler(req('download'));
  if(variant==='allowed'){
   assert.equal(outcome.status,200);assert.match(outcome.headers.get('content-disposition'),/^attachment;/);
   assert.equal(outcome.headers.get('cache-control'),'private, no-store');assert.deepEqual(Buffer.from(await outcome.arrayBuffer()),fixture);
   assert.equal(gateCalls,2);
  }
  if(variant==='changed')assert.equal(outcome.status,403);
  if(variant==='corrupt')assert.equal(outcome.status,409);
 }
});
