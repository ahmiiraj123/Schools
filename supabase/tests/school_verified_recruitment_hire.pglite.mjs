import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {createPortalHandler} from '../functions/schools-application-portal/handler.mjs';
import {createOnboardingInviteHandler} from '../functions/schools-onboarding-invites/handler.mjs';
const {PGlite}=await import(process.env.PGLITE_MODULE||'@electric-sql/pglite');
const {pgcrypto}=await import('@electric-sql/pglite/contrib/pgcrypto');
const db=new PGlite({extensions:{pgcrypto}});
const src=(name)=>readFileSync(new URL('../migrations/'+name,import.meta.url),'utf8');
const base=readFileSync(new URL('../../tests/schools-onboarding-invites.test.sql',import.meta.url),'utf8');
await db.exec(base.split('\\ir ')[0].split('\n').slice(1).join('\n'));
await db.exec(`alter table public.schools add column slug text;
 update public.schools set slug='synthetic-'||id::text;
 create schema extensions;create extension pgcrypto schema extensions;
 create table public.school_admissions(id uuid,school_id uuid,stage text);
 create table schools_private.verified_admission_intake(school_id uuid,reference uuid,admission_id uuid,completed_at timestamptz);
 create table schools_private.guardians(school_id uuid,student_id uuid,guardian_user_id uuid,verified_at timestamptz,primary key(school_id,guardian_user_id,student_id));
 create function schools_private.student_profile_staff(uuid) returns boolean language sql as $$select false$$;
 create function schools_private.set_student_account(uuid,uuid,uuid,boolean) returns void language sql as $$select$$;
 create function public.schools_set_student_account(uuid,uuid,uuid,boolean) returns void language sql as $$select$$;`);
for(const n of ['20261216130000_schools_onboarding_invites.sql','20261216220400_schools_guardian_invites.sql','20261217046000_schools_recruitment.sql','20261219003400_schools_application_tracking_core.sql','20261219003600_schools_verified_job_cv.sql','20261219003800_schools_verified_recruitment_hire.sql','20261219013200_schools_application_receipt_outbox.sql','20261219170000_schools_application_status_sync.sql','20261219174715_schools_job_portal_close_on_hire.sql','20261219175200_schools_synthetic_hire_route.sql'])await db.exec(src(n));
const school='10000000-0000-0000-0000-000000000001', other='10000000-0000-0000-0000-000000000002';
const owner='20000000-0000-0000-0000-000000000001',existing='20000000-0000-0000-0000-000000000003';
const uuid=n=>'40000000-0000-0000-0000-'+String(n).padStart(12,'0');
const [job,fail,race,pass,legacy,failedUser,raceUser,passUser,manual,early,earlyUser,manualUser,notFixture]=Array.from({length:13},(_,i)=>uuid(i+1));
await db.query("insert into schools_private.recruitment_vacancies(school_id,id,title,role,location,description,closing_date,status,published_at) values($1,$2,'Fixture','teacher','Fixture','Fixture',current_date+1,'published',now())",[school,job]);
const tracking={};
const request=(email,reference=null,s=school)=>db.query('select public.schools_portal_request_link($1,$2,$3,$4,$5,$6) val',
 [s,'job',email,reference,reference?null:'self',reference?null:job]).then(r=>r.rows[0].val);
const exchange=(token,s=school)=>db.query('select public.schools_portal_exchange($1,$2) val',[s,token]).then(r=>r.rows[0].val);
const status=(session,s=school)=>db.query('select public.schools_portal_session_context($1,$2,$3) val',[session,'job',s]).then(r=>r.rows[0].val);
for(const [id,user,email,verified] of [[fail,failedUser,'fail@example.invalid',true],[race,raceUser,'race@example.invalid',true],[pass,passUser,'pass@example.invalid',true],[legacy,null,'legacy@example.invalid',false],[manual,manualUser,'manual@example.invalid',true],[early,earlyUser,'early@example.invalid',true],[notFixture,null,'candidate@not-synthetic.invalid',true]]){
 if(user)await db.query("insert into auth.users values($1,$2,now())",[user,email]);
 let session,portalId;
 if(verified){
  session=await exchange((await request(email)).token);
  portalId=(await status(session)).intake_id;
 }
 await db.query("insert into schools_private.recruitment_applications(school_id,vacancy_id,id,name,email,status,portal_intake_id) values($1,$2,$3,'Fixture',$4,'interview',$5)",[school,job,id,email,portalId??null]);
 if(verified){
  const issued=id===early?null:(await db.query("select public.schools_portal_finalize($1,'job',$2,$3) val",[school,session,id])).rows[0].val;
  tracking[id]={email,session,portalId,number:issued?.applicationNumber};
 }
}
const five=[['applicant@example.invalid',70],['hr@example.invalid',71],['teacher-cv@example.invalid',72],
 ['other-owner@example.invalid',73],['administrator-cv@example.invalid',74]];
for(const [email,n] of five)await db.query('insert into auth.users values($1,$2,now())',[uuid(n),email]);
for(const [tenant,n,memberRole] of [[school,71,'hr_manager'],[school,72,'teacher'],[other,73,'owner'],[school,74,'administrator']]){
 await db.query('insert into public.school_memberships values($1,$2,$3,true)',[tenant,uuid(n),memberRole]);
}
const candidateEmail=five[0][0],candidateSession=await exchange((await request(candidateEmail)).token);
const pdf=Buffer.from('%PDF-1.7\\n%%EOF').toString('base64');
const claim=async(user,role,aal='aal1')=>db.exec(`reset role;set role ${role};set request.jwt.claim.sub='${user}';set request.jwt.claim.aal='${aal}';`);
const call=async(sql,args)=>(await db.query(sql,args)).rows[0].val;
const reserve=(id,s=school,actor=owner)=>call('select public.schools_reserve_recruitment_hire($1,$2,$3) val',[actor,s,id]);
const finish=(id,ok)=>call('select public.schools_onboarding_invite_finish($1,null,$2) val',[id,ok]);
const accept=(id)=>call('select public.schools_accept_onboarding_invite($1) val',[id]);
const appStatus=id=>call('select status val from schools_private.recruitment_applications where id=$1',[id]);
const manage=(action,input,tenant=school)=>call('select public.schools_manage_recruitment($1,$2,$3) val',[tenant,action,JSON.stringify(input)]);
const cv=(id,tenant=school)=>manage('download_cv',{id},tenant);
await claim(owner,'service_role');
const candidate=(await call('select public.schools_submit_verified_job_application($1,$2,$3,$4,$5,$6) val',[candidateSession,school,job,'Synthetic Candidate','',pdf])).application_id;
await call("select public.schools_portal_finalize($1,'job',$2,$3) val",[school,candidateSession,candidate]);
await assert.rejects(cv(candidate),e=>e.code==='42501');
await claim(uuid(70),'anon');await assert.rejects(cv(candidate),e=>e.code==='42501');
for(const unrelated of [uuid(70),uuid(71),uuid(72),uuid(73)]){
 await claim(unrelated,'authenticated');
 await assert.rejects(cv(candidate),e=>e.code==='42501');
}
await claim(uuid(73),'authenticated');assert.equal(await cv(candidate,other),null);
for(const recruiter of [owner,uuid(74)]){
 await claim(recruiter,'authenticated');
 assert.deepEqual(await cv(candidate),{pdf_base64:pdf});
 assert.equal(await cv(legacy),null);
 const rows=await manage('applications',{vacancy_id:job});
 assert.equal(rows.find(row=>row.id===candidate).cv_available,true);
 assert.equal(rows.some(row=>Object.hasOwn(row,'pdf_base64')),false);
}
const applicantOrigin='https://applicant.synthetic.test';
const applicantEdge=createPortalHandler({origin:applicantOrigin,enabled:true,rpc:async action=>{
 if(action==='status')return {kind:'job',applicationNumber:'JOB-1234567ABCDEF012',stage:'received',pdf_base64:pdf};
 throw Error('Applicant download must never reach an RPC');
},verifyChallenge:async()=>false,sendMail:async()=>{throw Error('Fixture must not send mail');}});
const applicantCall=action=>applicantEdge(new Request(applicantOrigin+'/portal',{method:'POST',
 headers:{origin:applicantOrigin,'content-type':'application/json'},body:JSON.stringify({action,session:candidateSession,input:{id:candidate}})}));
assert.equal((await applicantCall('download_cv')).status,400);
assert.deepEqual(await (await applicantCall('status')).json(),{kind:'job',applicationNumber:'JOB-1234567ABCDEF012',stage:'received'});

await claim(owner,'authenticated','aal1');
await assert.rejects(call('select public.schools_onboarding_invite_actor($1) val',[school]),e=>e.code==='42501');
await assert.rejects(reserve(pass),e=>e.code==='42501');
await claim(owner,'authenticated','aal2');
assert.equal(await call('select public.schools_onboarding_invite_actor($1) val',[school]),owner);
await claim(owner,'service_role');
assert.equal((await reserve(pass,other)).code,'not_authorized');
assert.equal((await reserve(pass,school,existing)).code,'not_authorized');
assert.equal((await reserve(legacy)).code,'invalid_request');
const f=await reserve(fail);assert.equal(f.code,'reserved');assert.equal(f.email,'fail@example.invalid');
assert.equal(await finish(f.invite_id,false),false);
assert.equal((await reserve(fail)).code,'invite_needs_review');
const r=await reserve(race);assert.equal(await finish(r.invite_id,true),true);
const stagedOrigin='https://verified-hire.synthetic.test',stagedProject='https://synthetichire.supabase.co';
const routeRequests=[];const sink=[];
const stageConfig={enabled:true,origin:stagedOrigin,project:stagedProject,callbackReady:true};
const handler=createOnboardingInviteHandler({supabaseUrl:stagedProject,anonKey:'fixture-anon',serviceKey:'fixture-service',hiringStage:stageConfig,fetcher:async(url,opts)=>{
 const u=new URL(url),p=JSON.parse(opts.body);routeRequests.push(u.pathname);assert.equal(u.origin,stagedProject);
 if(u.pathname.endsWith('schools_onboarding_invite_actor')){
  assert.equal(opts.headers.authorization,'Bearer synthetic.owner.aal2');
  await claim(owner,'authenticated','aal2');
  return Response.json(await call('select public.schools_onboarding_invite_actor($1) val',[p.p_school_id]));
 }
 if(u.pathname.endsWith('schools_reserve_synthetic_recruitment_hire')){
  await claim(owner,'service_role');
  return Response.json(await call('select public.schools_reserve_synthetic_recruitment_hire($1,$2,$3) val',[p.p_actor_id,p.p_school_id,p.p_application_id]));
 }
 if(u.pathname==='/auth/v1/otp'){
  assert.deepEqual(p,{email:'pass@example.invalid',create_user:false});
  assert.equal(u.searchParams.get('redirect_to'),stagedOrigin+'/account');
  sink.push('mock accepted');return Response.json({});
 }
 if(u.pathname.endsWith('schools_onboarding_invite_finish')){
  assert.equal(p.p_auth_user_id,null);
  await claim(owner,'service_role');
  return Response.json(await finish(p.p_invite_id,p.p_provider_submitted));
 }
 throw Error('No real transport in this fixture.');
}});
const hireRequest=(site,body)=>new Request(stagedProject+'/functions/v1/schools-onboarding-invites',{
 method:'POST',headers:{origin:site,authorization:'Bearer synthetic.owner.aal2','content-type':'application/json'},
 body:JSON.stringify(body),
});
const hireBody={kind:'hire',school_id:school,application_id:pass};
assert.equal((await handler(hireRequest('https://schools-workspace-live.pages.dev',hireBody))).ok,false);
assert.equal((await handler(hireRequest(stagedOrigin,{...hireBody,email:'different@example.invalid'}))).status,400);
assert.deepEqual(routeRequests,[]);
assert.equal((await handler(hireRequest(stagedOrigin,{...hireBody,application_id:notFixture}))).status,400);
assert.equal(sink.length,0,'A non-fixture address is refused before the invitation and delivery.');
await db.exec('reset role');
assert.equal(await call('select count(*)::int val from schools_private.recruitment_hires where application_id=$1',[notFixture]),0);
const approval=await handler(hireRequest(stagedOrigin,hireBody));
assert.equal(approval.status,201);
assert.deepEqual(await approval.json(),{status:'invite_requested'});
assert.equal(sink.length,1);
await db.exec('reset role');
const p={invite_id:await call('select invite_id val from schools_private.recruitment_hires where application_id=$1',[pass])};
await claim(owner,'service_role');
const earlyInvite=await reserve(early);assert.equal(await finish(earlyInvite.invite_id,true),true);
const ordinaryInvite=await call("select public.schools_onboarding_invite_reserve($1,$2,'staff','manual@example.invalid','librarian',null) val",[owner,school]);
assert.equal(ordinaryInvite.code,'reserved');
assert.equal(await finish(ordinaryInvite.invite_id,true),true);
assert.equal((await reserve(pass)).code,'hire_already_approved');
const t=tracking[pass],pendingAccess=(await request(t.email,t.number)).token;
assert.equal((await status(t.session)).stage,'interview','Issuing an invitation does not revoke applicant access.');
assert.equal((await status(tracking[fail].session)).stage,'interview','A failed invitation delivery never revokes access.');
await claim(failedUser,'authenticated');
await assert.rejects(accept(p.invite_id),e=>e.code==='42501');
await assert.rejects(accept(f.invite_id),e=>e.code==='42501');
await db.exec('reset role');
assert.equal(await appStatus(fail),'interview');assert.equal(await appStatus(pass),'interview');
assert.ok(await status(t.session),'An account mismatch does not revoke the selected applicant.');
await db.query("update schools_private.recruitment_applications set status='closed' where id=$1 and school_id=$2",[manual,school]);
assert.equal((await status(tracking[manual].session)).stage,'closed','Manual case closure leaves status tracking readable.');
await db.query("insert into public.school_memberships(school_id,user_id,role,active) values($1,$2,'librarian',true)",[school,raceUser]);
await claim(raceUser,'authenticated');
await assert.rejects(accept(r.invite_id),e=>e.code==='42501');
await db.exec('reset role');
assert.equal(await appStatus(race),'interview');
assert.ok(await status(tracking[race].session),'An existing membership race cannot revoke the applicant portal.');
assert.equal(await call("select count(*)::int val from public.school_memberships where school_id=$1 and user_id=$2 and role='teacher'",[school,raceUser]),0);
await claim(passUser,'authenticated');
assert.equal((await accept(p.invite_id)).role,'teacher');
await db.exec('reset role');
assert.equal(await appStatus(pass),'closed');assert.equal(await appStatus(legacy),'interview');
assert.equal(await call("select count(*)::int val from public.school_memberships where school_id=$1 and user_id=$2 and role='teacher' and active",[school,passUser]),1);
assert.equal(await status(t.session),null,'Accepted job onboarding revokes the active portal session in the same transaction.');
assert.equal(await request(t.email,t.number),null,'The hired applicant cannot request another portal link.');
assert.equal(await exchange(pendingAccess),null,'An unused link minted before hire cannot reopen the portal.');
assert.ok(await status(tracking[manual].session),'Unrelated applicants are unaffected.');
await claim(manualUser,'authenticated');
assert.equal((await accept(ordinaryInvite.invite_id)).role,'librarian');
await db.exec('reset role');
assert.ok(await status(tracking[manual].session),'Ordinary staff onboarding without an approved hire never revokes the portal.');
await claim(earlyUser,'authenticated');
assert.equal((await accept(earlyInvite.invite_id)).role,'teacher','A completed job can be hired during interrupted tracker finalization.');
await db.exec('reset role');
assert.equal(await status(tracking[early].session),null,'A linked job hire also closes its unpublished temporary portal.');
assert.equal((await db.query("select public.schools_portal_finalize($1,'job',$2,$3) val",[school,tracking[early].session,early])).rows[0].val,null);
await db.close();
console.log('Synthetic Edge hire-to-revocation and hiring checks passed: AAL2 actor, scope, verified receipt, failed-send review, existing-role race, accepted-only revocation, interrupted finalization and no legacy changes.');
