import test from 'node:test';
import assert from 'node:assert/strict';
import {careersHandler} from '../supabase/functions/schools-careers/handler.mjs';
const origin='https://careers.example.org', slug='sample-academy', vacancy_id='61000000-0000-0000-0000-000000000001';
const env={CAREERS_PUBLIC_ORIGINS:origin,TURNSTILE_SECRET_KEY:'synthetic-secret'};
const req=(body,from=origin)=>new Request('https://test.supabase.co/functions/v1/schools-careers',{method:'POST',headers:{Origin:from,'Content-Type':'application/json'},body:JSON.stringify(body)});
const application={action:'apply',school_slug:slug,vacancy_id,name:'Example Applicant',email:'EXAMPLE@example.org',message:'Interest',challenge_token:'fixture-token'};
test('listing maps to public RPC only and reports whether application setup is ready',async()=>{
 const calls=[];
 const run=careersHandler({env,verify:async()=>{throw Error('Not needed for listing');},database:async(...args)=>{calls.push(args);return {school_name:'Sample',vacancies:[]};}});
 assert.deepEqual(await (await run(req({action:'list',school_slug:slug}))).json(),{school_name:'Sample',vacancies:[],applications_enabled:true});
 assert.deepEqual(calls,[[slug,'list',{}]]);
});
test('requires exact configured origin and a working Turnstile before touching database',async()=>{
 for(const [setup,host,result] of [[{},origin,null],[env,'https://lookalike.example.org',null],[env,origin,{success:true,hostname:'other.example.org',action:'schools-careers'}],[env,origin,{success:true,hostname:'careers.example.org',action:'other'}]]){
  const run=careersHandler({env:setup,verify:async()=>result,database:async()=>assert.fail('should not write')});
  assert.notEqual((await run(req(application,host))).status,200);
 }
});
test('anonymous application passes only validated contact details and normalizes email',async()=>{
 const calls=[];
 const run=careersHandler({env,verify:async(token,secret)=>{assert.equal(token,'fixture-token');assert.equal(secret,'synthetic-secret');return {success:true,hostname:'careers.example.org',action:'schools-careers'};},
  database:async(...args)=>{calls.push(args);return {ok:true};}});
 assert.equal((await run(req({...application,name:'X'.repeat(121)}))).status,400);
 assert.equal((await run(req(application))).status,200);
 assert.deepEqual(calls,[[slug,'apply',{vacancy_id,name:'Example Applicant',email:'example@example.org',message:'Interest'}]]);
});
test('rejects oversized bodies and maintains privacy on closed jobs and failed writes',async()=>{
 const run=careersHandler({env,verify:async()=>({success:true,hostname:'careers.example.org',action:'schools-careers'}),database:async()=>null});
 assert.equal((await run(req({...application,message:'🙂'.repeat(7000)}))).status,413);
 const result=await run(req(application));assert.equal(result.status,404);
 assert.match((await result.json()).error,/not available/i);assert.equal(result.headers.get('Cache-Control'),'no-store');
});
