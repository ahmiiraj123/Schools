import test from 'node:test';
import assert from 'node:assert/strict';
import {createStaffInviteHandler,SCHOOLS_ORIGIN,inviteRpcDependencies} from './handler.mjs';
const school='10000000-0000-0000-0000-000000000001', actor='20000000-0000-0000-0000-000000000001';
const id='30000000-0000-0000-0000-000000000001', bearer='x'.repeat(50),token='a'.repeat(64);
const defaults={school_id:school,email:'New.Staff@example.invalid',role:'teacher'};
const req=(payload=defaults,origin=SCHOOLS_ORIGIN)=>new Request('https://function.example.invalid/owner-invite',
 {method:'POST',headers:{origin,authorization:'Bearer '+bearer,'content-type':'application/json'},body:JSON.stringify(payload)});
test('disabled by default and exact origin rejects deceptive hosts without CORS',async()=>{
 const off=createStaffInviteHandler();
 assert.equal((await off(req())).status,503);
 const evil=await off(req(defaults,SCHOOLS_ORIGIN+'.evil.example.invalid'));
 assert.equal(evil.status,403);assert.equal(evil.headers.get('access-control-allow-origin'),null);
 const preflight=await off(new Request('https://function.example.invalid',{method:'OPTIONS',headers:{origin:SCHOOLS_ORIGIN}}));
 assert.equal(preflight.status,204);assert.equal(preflight.headers.get('access-control-allow-origin'),SCHOOLS_ORIGIN);
});
const mock={enabled:true,authBootstrapReady:true,
 authorizeOwner:async (jwt,tenant)=>{assert.equal(jwt,bearer);assert.equal(tenant,school);return actor;},
 prepareInvite:async values=>{
   assert.deepEqual(values,{actor,schoolId:school,email:'new.staff@example.invalid',role:'teacher'});
   return {invite_id:id,expires_at:'2030-01-01T00:00:00Z',token};
 }, revokeInvite:async()=>{throw Error('Not expected');},sendApprovedInvite:async ()=>true};
test('uses attested actor and sends only an exact Cloudflare fragment; omits recipient and token from response',async()=>{
 const handle=createStaffInviteHandler({...mock,sendApprovedInvite:async invitation=>{
   assert.equal(invitation.inviteId,id);
   assert.equal(invitation.acceptanceUrl,SCHOOLS_ORIGIN+'/account#staff-invite='+token);
   return true;
 }});
 const sent=await handle(req());
 assert.equal(sent.status,201);assert.equal(sent.headers.get('cache-control'),'no-store');
 assert.deepEqual(await sent.json(),{invite_id:id,expires_at:'2030-01-01T00:00:00Z',status:'submitted_for_delivery'});
});
test('filters privilege elevation before any auth/DB access and revokes on rejected transport',async()=>{
 let count=0; const secured=createStaffInviteHandler({...mock,authorizeOwner:async()=>{count++;return actor;}});
 assert.equal((await secured(req({...defaults,role:'owner'}))).status,400);
 assert.equal((await secured(req({...defaults,alt_origin:'https://example.invalid'}))).status,400);assert.equal(count,0);
 assert.equal((await secured(req({...defaults,email:'a'.repeat(7000)+'@example.invalid'}))).status,400);
 const unauthorized=createStaffInviteHandler({...mock,authorizeOwner:async()=>null});
 assert.equal((await unauthorized(req())).status,403);
 let revoked=false;
 const bad=createStaffInviteHandler({...mock,sendApprovedInvite:async()=>false,
  revokeInvite:async (jwt,tenant,row)=>{assert.deepEqual([jwt,tenant,row],[bearer,school,id]);revoked=true;return true;}});
 assert.equal((await bad(req())).status,502);assert.equal(revoked,true);
});

test('RPC adapter uses owner bearer for attestation and backend client for sealed token',async()=>{
 const calls=[];
 const dependencies=inviteRpcDependencies({
   userRpc:async (...args)=>{calls.push(['owner',...args]);return {data:actor};},
   serviceRpc:async (...args)=>{calls.push(['backend',...args]);return {data:{invite_id:id,token,expires_at:'2030-01-01T00:00:00Z'}};},
 });
 const handle=createStaffInviteHandler({enabled:true,authBootstrapReady:true,
  ...dependencies,sendApprovedInvite:async()=>true});
 assert.equal((await handle(req())).status,201);
 assert.deepEqual(calls,[
   ['owner',bearer,'schools_assert_staff_inviter',{p_school_id:school}],
   ['backend','schools_prepare_staff_invite',{p_actor:actor,p_school_id:school,p_email:'new.staff@example.invalid',p_role:'teacher'}],
 ]);
});
