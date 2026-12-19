import test from 'node:test';
import assert from 'node:assert/strict';
import {createPortalHandler} from '../supabase/functions/schools-application-portal/handler.mjs';
const origin='https://schools-workspace-live.pages.dev',key='a'.repeat(64);
const request=(body,domain=origin)=>new Request(origin+'/application-status',{method:'POST',headers:{origin:domain,'content-type':'application/json'},body:JSON.stringify(body)});
const cfg={origin,enabled:true,verifyChallenge:async()=>true,sendMail:async()=>{}};
test('resend is gated, bound to verified destination and does not disclose membership',async()=>{
 const mail=[];const base={...cfg,sendMail:async msg=>mail.push(msg)};
 const payload={action:'request-link',kind:'admission',email:' guardian@sample.test ',applicationNumber:'ADM-1234567ABCDEF012',challenge:'ok'};
 const make=(r,extra={})=>createPortalHandler({...base,rpc:async()=>r,...extra});
 assert.deepEqual(await (await make(null)(request(payload))).json(),{accepted:true});
 assert.deepEqual(await (await make({token:key})(request(payload))).json(),{accepted:true});
 assert.equal(mail.length,1);assert.equal(mail[0].to,'guardian@sample.test');
 assert.match(mail[0].url,/^https:\/\/schools-workspace-live.pages.dev\/application-status.html#access=[a-f0-9]{64}$/);
 assert.equal((await make({token:key},{verifyChallenge:async()=>false})(request(payload))).status,400);
 assert.equal((await make({token:key})(request(payload,'https://different.test'))).status,403);
});
test('status is scoped by session and strips personal data and private notes',async()=>{
 const h=createPortalHandler({...cfg,rpc:async (action,p)=>{assert.equal(action,'status');assert.equal(p.session,key);
 return {kind:'job',applicationNumber:'JOB-1234567ABCDEF012',stage:'reviewing',secret:'do not return',email:'do not return',notes:'do not return'};}});
 assert.deepEqual(await (await h(request({action:'status',session:key}))).json(),{kind:'job',applicationNumber:'JOB-1234567ABCDEF012',stage:'reviewing'});
 assert.equal((await h(request({action:'status',session:'bad'}))).status,400);
});
test('an exchanged link returns only session credential or a clear generic failure',async()=>{
 for(const server of [key,null]){
  const h=createPortalHandler({...cfg,rpc:async(a,p)=>{assert.equal(a,'exchange');assert.equal(p.token,key);return server;}});
  const r=await h(request({action:'exchange',token:key}));
  assert.equal(r.status,server?200:401);
  assert.equal(r.headers.get('cache-control'),'no-store');
  assert.deepEqual(await r.json(),server?{session:server}:{error:'invalid_or_expired'});
 }
});
test('verified submission reports durable receipt state and never sends inline',async()=>{
 const sent=[];
 const h=createPortalHandler({...cfg,sendMail:async msg=>sent.push(msg),rpc:async(action,p)=>{
  assert.equal(action,'admission-submit');assert.equal(p.session,key);
  return {applicationNumber:'ADM-1234567ABCDEF012',stage:'submitted',receiptQueued:true,email:'guardian@sample.test',token:key};
 }});
 const r=await h(request({action:'admission-submit',session:key,input:{confirmed:true}}));
 const d=await r.json();assert.equal(d.applicationNumber,'ADM-1234567ABCDEF012');
 assert.equal(d.token,undefined);assert.equal(d.email,undefined);assert.equal(d.emailSent,false);assert.equal(d.receiptQueued,true);
 assert.equal(sent.length,0);
});

import {applicationOrigin,isApplicationChallenge} from '../supabase/functions/schools-application-portal/origin.mjs';
test('an explicit staging origin binds both magic links and Turnstile; invalid env cannot activate',async()=>{
 const staging=applicationOrigin('https://schools-staging.example.test/');
 assert.deepEqual(staging,{origin:'https://schools-staging.example.test',hostname:'schools-staging.example.test'});
 for(const value of [undefined,'','http://schools-staging.example.test','https://evil.test@schools-staging.example.test','https://schools-staging.example.test/path','https://schools-staging.example.test#evil','https://schools-staging.example.test:5555','https://127.0.0.1','https://schools-staging.example.test.'])assert.equal(applicationOrigin(value),null);
 const challenge={success:true,action:'application_portal',hostname:staging.hostname};
 assert.equal(isApplicationChallenge(challenge,staging),true);
 assert.equal(isApplicationChallenge({...challenge,hostname:'schools-workspace-live.pages.dev'},staging),false);
 assert.equal(isApplicationChallenge({...challenge,action:'public_admissions'},staging),false);
 assert.equal(isApplicationChallenge(challenge,null),false);
 const endpoint=createPortalHandler({origin:staging.origin,enabled:false});
 const denied=await endpoint(new Request('https://edge.example.test/',{method:'POST',headers:{origin:'https://schools-workspace-live.pages.dev'}}));
 const off=await endpoint(new Request('https://edge.example.test/',{method:'POST',headers:{origin:staging.origin}}));
 assert.equal(denied.status,403);assert.equal(off.status,503);
});

test('unverified start options expose only eligible target names and IDs',async()=>{
 const branch='10000000-0001-4000-8000-000000000001';
 const h=createPortalHandler({...cfg,rpc:async (action,p)=>{
  assert.equal(action,'options');assert.deepEqual(p,{kind:'admission'});
  return [{id:branch,label:'Synthetic branch',private_note:'hidden'}, {id:'invalid',label:'invalid'}];
 }});
 const result=await h(request({action:'options',kind:'admission'}));
 assert.equal(result.status,200);
 assert.deepEqual(await result.json(),{targets:[{id:branch,label:'Synthetic branch'}]});
 assert.equal((await h(request({action:'options',kind:'unknown'}))).status,400);
});
