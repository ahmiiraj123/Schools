import test from 'node:test';
import assert from 'node:assert/strict';
import {spawn} from 'node:child_process';
import {createOnboardingInviteHandler} from '../supabase/functions/schools-onboarding-invites/handler.mjs';
const origin='https://schools-workspace-live.pages.dev', project='https://schoolsfixture.supabase.co';
const school='10000000-0000-0000-0000-000000000001',actor='20000000-0000-0000-0000-000000000001',
 student='30000000-0000-0000-0000-000000000001',invite='40000000-0000-0000-0000-000000000001';
const createReq=(payload,site=origin)=>new Request('https://fixture.example.invalid/functions/v1/schools-onboarding-invites',{
 method:'POST',headers:{origin:site,authorization:'Bearer fixture.test.token',apikey:'fixture-anon','content-type':'application/json'},body:JSON.stringify(payload),
});
const settings={supabaseUrl:project,anonKey:'fixture-anon',serviceKey:'fixture-service',sendingEnabled:true,authCallbackReady:true};

async function mailFixture(recipient,kind,redirect){
 if(!process.env.MAILPIT_FIXTURE)return;
 await new Promise((resolve,reject)=>{
   const p=spawn('curl',['-fsS','--max-time','8','--url','smtp://127.0.0.1:1025','--mail-from','fixture@example.invalid','--mail-rcpt',recipient,'--upload-file','-'],
      {stdio:['pipe','ignore','ignore']});
   p.once('error',reject);p.once('close',code=>code===0?resolve():reject(Error('Local Mailpit SMTP failed')));
   p.stdin.end(['From: fixture@example.invalid','To: '+recipient,'Subject: Synthetic '+kind,'','Callback: '+redirect,''].join('\r\n'));
 });
}
test('default off, rejects other origins and rejects owner staff elevation without calling backend',async()=>{
 const off=createOnboardingInviteHandler({fetcher:()=>{throw Error('Unexpected fetch');}});
 const req={kind:'staff',school_id:school,email:'fixture-staff@example.invalid',role:'teacher'};
 assert.equal((await off(createReq(req))).status,503);
 const other=await off(createReq(req,origin+'.example.invalid'));
 assert.equal(other.status,403);assert.equal(other.headers.get('access-control-allow-origin'),null);
 const on=createOnboardingInviteHandler({...settings,fetcher:()=>{throw Error('Unexpected fetch');}});
 assert.equal((await on(createReq({...req,role:'owner'}))).status,400);
 assert.equal((await on(createReq({...req,actor_id:actor}))).status,400);
});

test('existing and new staff/student delivery exact Auth endpoints and no leaked recipient or ID',async()=>{
 for(const kind of ['staff','student','guardian']){
   const mailKind=kind==='student'?'new':'existing', email='fixture-'+kind+'@example.invalid';
   const routes=[];
   const handle=createOnboardingInviteHandler({...settings,fetcher:async(url,opt)=>{
     routes.push(url);
     const u=new URL(url), args=JSON.parse(opt.body);
     assert.equal(opt.redirect,'error');assert.ok(opt.signal);assert.equal(u.origin,project);
     switch(u.pathname){
       case '/rest/v1/rpc/schools_onboarding_invite_actor':
         assert.equal(opt.headers.authorization,'Bearer fixture.test.token');assert.deepEqual(args,{p_school_id:school});
         return Response.json(actor);
       case '/rest/v1/rpc/schools_onboarding_invite_reserve':
         assert.equal(opt.headers.authorization,'Bearer fixture-service');
         assert.deepEqual(args,{p_actor_id:actor,p_school_id:school,p_kind:kind,p_email:email,p_role:kind==='staff'?'teacher':kind==='guardian'?'parent':'student',p_student_id:kind==='staff'?null:student});
         return Response.json({code:'reserved',invite_id:invite,mail_kind:mailKind});
       case '/auth/v1/otp':
         assert.equal(mailKind,'existing');assert.deepEqual(args,{email,create_user:false});
         assert.equal(u.searchParams.get('redirect_to'),origin+'/account');
         await mailFixture(email,'existing',origin+'/account');
         return Response.json({});
       case '/auth/v1/invite':
         assert.equal(mailKind,'new');assert.equal(opt.headers.authorization,'Bearer fixture-service');assert.deepEqual(args,{email});
         assert.equal(u.searchParams.get('redirect_to'),origin+'/account');
         await mailFixture(email,'new',origin+'/account');
         return Response.json({id:actor,email});
       case '/rest/v1/rpc/schools_onboarding_invite_finish':
         assert.deepEqual(args,{p_invite_id:invite,p_auth_user_id:kind==='student'?actor:null,p_provider_submitted:true});
         return Response.json(true);
       default:throw Error('Unexpected endpoint');
     }
   }});
   const response=await handle(createReq({kind,school_id:school,email,...(kind==='staff'?{role:'teacher'}:{student_id:student,...(kind==='guardian'?{verified:true}:{})})}));
   assert.equal(response.status,201);assert.deepEqual(await response.json(),{status:'invite_requested'});
   assert.equal(response.headers.get('cache-control'),'no-store');assert.equal(routes.length,4);
 }
 if(process.env.MAILPIT_FIXTURE){
   const inbox=await fetch('http://127.0.0.1:8025/api/v1/messages').then(r=>r.json());
   for(const kind of ['existing','new'])assert.ok(inbox.messages.some(m=>m.Subject==='Synthetic '+kind));
 }
});

test('unknown provider outcome is held for review and never retried',async()=>{
 let sends=0;
 const handler=createOnboardingInviteHandler({...settings,fetcher:async(url,opt)=>{
   if(url.endsWith('_actor'))return Response.json(actor);
   if(url.endsWith('_reserve'))return Response.json({code:'reserved',invite_id:invite,mail_kind:'new'});
   if(url.includes('/auth/v1/invite')){sends++;throw Error('Timeout with unknown outcome');}
   assert.ok(url.endsWith('_finish'));assert.deepEqual(JSON.parse(opt.body),{p_invite_id:invite,p_auth_user_id:null,p_provider_submitted:false});return Response.json(false);
 }});
 const response=await handler(createReq({kind:'student',school_id:school,student_id:student,email:'fixture@example.invalid'}));
 assert.equal(response.status,409);assert.deepEqual(await response.json(),{code:'invite_needs_review'});assert.equal(sends,1);
});

test('guardian send refuses an unverified relationship or a missing pupil before mail',async()=>{
 const handle=createOnboardingInviteHandler({...settings,fetcher:()=>{throw Error('Unexpected fetch');}});
 const payload={kind:'guardian',school_id:school,student_id:student,email:'guardian@example.invalid'};
 assert.equal((await handle(createReq(payload))).status,400);
 assert.equal((await handle(createReq({...payload,verified:true,student_id:null}))).status,400);
});

test('synthetic hire route refuses disabled config and the production origin/project before reserving anything',async()=>{
 const stage='https://verified-hire.synthetic.test';
 const req={kind:'hire',school_id:school,application_id:student};
 const noNetwork=()=>{throw Error('Unexpected backend request');};
 const config={enabled:true,origin:stage,project,callbackReady:true};
 for(const cfg of [null,{...config,enabled:false},{...config,project:'https://different.supabase.co'},
  {...config,callbackReady:false},{...config,origin:'https://verification.pages.dev'}]){
  const handler=createOnboardingInviteHandler({...settings,hiringStage:cfg,fetcher:noNetwork});
  assert.equal((await handler(createReq(req,stage))).status,403);
 }
 const productionProject='https://rjtqpzdybheyvbobelml.supabase.co';
 const forbidden=createOnboardingInviteHandler({...settings,supabaseUrl:productionProject,
  hiringStage:{...config,project:productionProject},fetcher:noNetwork});
 assert.equal((await forbidden(createReq(req,stage))).status,403);
 const on=createOnboardingInviteHandler({...settings,hiringStage:config,fetcher:noNetwork});
 assert.equal((await on(createReq(req))).status,503);
 for(const payload of [{...req,email:'different@example.invalid'},{...req,role:'owner'},
  {kind:'staff',school_id:school,email:'fixture@example.invalid',role:'teacher'}]){
  assert.equal((await on(createReq(payload,stage))).status,400);
 }
});
