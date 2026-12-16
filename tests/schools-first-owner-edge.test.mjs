import assert from 'node:assert/strict';
import {createHandler} from '../supabase/functions/schools-first-owner/handler.mjs';
const origin='https://schools.example.invalid',redirectTo=origin+'/account.html';
const id='00000000-0000-4000-8000-000000000001',actor='00000000-0000-4000-8000-000000000002',request='00000000-0000-4000-8000-000000000003',user='00000000-0000-4000-8000-000000000004';
const email='owner@example.invalid',tok='user.token.fixt';
let calls=[],deny=false,ambiguous=false,already=false;
const config={supabaseUrl:'https://fixture.supabase.co',anonKey:'anon-fixture',serviceKey:'server-only',origin,redirectTo,sendingEnabled:true,
 fetcher:async(u,opt)=>{
  const url=new URL(u), path=url.pathname, body=JSON.parse(opt.body);calls.push(path);
  assert.equal(url.origin,'https://fixture.supabase.co');assert.equal(opt.redirect,'error');
  if(path.endsWith('_actor')){assert.equal(opt.headers.authorization,'Bearer '+tok);return deny?Response.json({},{status:403}):Response.json(actor)}
  assert.equal(opt.headers.authorization,'Bearer server-only');
  if(path.endsWith('_reserve')){assert.deepEqual(body,{p_school_id:id,p_email:email,p_actor_id:actor});return Response.json(already?{code:'invite_requested'}:{code:'reserved',request_id:request})}
  if(path==='/auth/v1/invite'){
   assert.equal(url.searchParams.get('redirect_to'),redirectTo);
   assert.deepEqual(body,{email,data:{schools_first_owner_nonce:request}});
   if(ambiguous)throw Error('upstream timed out');
   return Response.json({id:user,email,confirmation_token:'never-return'});
  }
  assert.equal(path,'/rest/v1/rpc/schools_first_owner_invite_finish');
  assert.deepEqual(body,{p_request_id:request,p_school_id:id,p_auth_user_id:ambiguous?null:user});
  return Response.json({code:ambiguous?'invite_needs_review':'invite_requested'});
 }};
const run=(handler,{at=origin,payload={school_id:id,owner_email:email},method='POST',authorization='Bearer '+tok}={})=>
 handler(new Request(origin+'/functions/v1/schools-first-owner',{method,headers:{origin:at,authorization,'content-type':'application/json'},...(method==='POST'?{body:JSON.stringify(payload)}:{})}));
const handler=createHandler(config);
let r=await run(handler,{at:'https://other.example.invalid'});assert.equal(r.status,403);assert.equal(r.headers.get('access-control-allow-origin'),null);
r=await run(handler,{method:'OPTIONS'});assert.equal(r.status,204);assert.equal(r.headers.get('access-control-allow-origin'),origin);
r=await run(handler,{payload:{school_id:id,owner_email:email,redirectTo:'https://outside.example.invalid'}});assert.equal(r.status,400);
r=await run(handler,{payload:{school_id:id,owner_email:email+'x'.repeat(4000)}});assert.equal(r.status,400);
assert.equal(calls.length,0);
deny=true;r=await run(handler);assert.equal(r.status,403);deny=false;
r=await run(createHandler({...config,sendingEnabled:false}));assert.equal((await r.json()).code,'mail_not_configured');assert.equal(calls.length,2);
r=await run(createHandler({...config,redirectTo:'https://other.example.invalid/account.html'}));assert.equal((await r.json()).code,'mail_not_configured');
r=await run(handler);assert.equal(r.status,201);
assert.deepEqual(await r.json(),{status:'invite_requested',school_id:id,email});
assert.equal(calls.filter(p=>p==='/auth/v1/invite').length,1);
already=true;r=await run(handler);assert.equal(r.status,201);assert.equal(calls.filter(p=>p==='/auth/v1/invite').length,1);
already=false;ambiguous=true;r=await run(handler);assert.equal(r.status,409);assert.equal((await r.json()).code,'invite_needs_review');
assert.equal(calls.filter(p=>p==='/auth/v1/invite').length,2);
console.log('Edge origin, MFA, mail readiness, invite commit, ambiguity and idempotency passed.');
