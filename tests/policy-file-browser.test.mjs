import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {runInNewContext} from 'node:vm';
import {allowed,eligible,transfer} from '../school-policy-transfer.mjs';
const origin='https://schools.example.org', base={origin,configured:origin,host:'https://exampleabc.supabase.co',key:'sb_publishable_test',token:'synthetic'};
const schoolId='fa50801c-d67d-4b5a-9cf4-0f49d9cf8474',documentId='a6513b11-6380-4280-bb58-0d6c76c4818e';
for(const candidate of ['https://account.github.io','https://tenant.pages.dev','https://tenant.vercel.app','http://schools.example.org','https://schools.example.org:444','https://schools.example.org/','https://127.0.0.1','https://localhost','https://staff@schools.example.org','null']){
 assert.equal(allowed(candidate,candidate),false,candidate);
}
assert.equal(allowed(origin,origin),true);
assert.equal(allowed(origin,undefined),false);
assert.equal(allowed('https://other.example.org',origin),false);
const pilot='https://schools-workspace-live.pages.dev';
assert.equal(allowed(pilot,pilot),true);
assert.equal(allowed('https://preview.schools-workspace-live.pages.dev',pilot),false);
const config=readFileSync(new URL('../school-config.js',import.meta.url),'utf8');
for(const origin of [pilot,'https://other.pages.dev','https://preview.schools-workspace-live.pages.dev']){
 const window={location:{origin}};runInNewContext(config,{window});
 assert.equal(window.SCHOOLS_POLICY_FILE_ORIGIN,origin===pilot?pilot:undefined);
}
const doc={id:documentId,extension:'pdf',kind:'policy',state:'draft_metadata'};
assert.deepEqual(eligible([doc,{...doc,kind:'other'},{...doc,state:'archived'},{...doc,extension:'docx'},{...doc,id:'not-a-uuid'}]),[doc]);
let calls=0;
const pdf='%PDF-1.7\n%%EOF';
const input={...base,schoolId,documentId,fetcher:async(url,options)=>{
 calls++;
 assert.equal(url,base.host+'/functions/v1/schools-policy-files');
 assert.equal(options.headers.Authorization,'Bearer synthetic');
 assert.equal(options.method,'POST');
 assert.equal(options.cache,'no-store');
 assert.equal(options.credentials,'omit');
 assert.equal(options.redirect,'error');
 if(options.body instanceof FormData){
  assert.equal(options.body.get('action'),'upload');
  assert.equal(options.body.get('schoolId'),schoolId);
  assert.equal(options.body.get('documentId'),documentId);
  assert.equal(await options.body.get('file').text(),pdf);
  return Response.json({stored:true},{status:201});
 }
 assert.deepEqual(JSON.parse(options.body),{action:'download',schoolId,documentId});
 return new Response(pdf,{headers:{'content-type':'application/pdf'}});
}};
await assert.rejects(transfer({...input,configured:undefined}),/unavailable/);
await assert.rejects(transfer({...input,origin:'https://account.github.io',configured:'https://account.github.io'}),/unavailable/);
await assert.rejects(transfer({...input,file:new Blob(['x'],{type:'text/html'})}),/select a pdf/i);
assert.equal(calls,0);
assert.equal(await transfer({...input,file:new Blob([pdf],{type:'application/pdf'})}),null);
assert.equal(await (await transfer(input)).text(),pdf);
assert.equal(calls,2);
await assert.rejects(transfer({...input,fetcher:async()=>new Response('<h1>Bad</h1>',{headers:{'content-type':'text/html'}})}),/verify/i);
await assert.rejects(transfer({...input,fetcher:async()=>new Response(new Uint8Array(5242881),{headers:{'content-type':'application/pdf'}})}),/exceeded/i);
console.log('Policy file browser contract: origin, document scope, upload and forced PDF download passed.');
