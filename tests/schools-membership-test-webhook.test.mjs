import test from 'node:test';
import assert from 'node:assert/strict';
import {createHmac} from 'node:crypto';
import {createMembershipTestWebhookHandler} from '../supabase/functions/schools-membership-test-webhook/handler.mjs';
const now=1797680000, secret='whsec_synthetic_fixture_only';
const fixture={id:'evt_fixture_1',object:'event',livemode:false,created:now-5,type:'invoice.paid',
 data:{object:{object:'invoice',id:'in_fixture_1',livemode:false,customer_name:'Never stored',payment_method_details:{card:{last4:'4242'}}}}};
const sign=(s,t=now,secretKey=secret)=>'t='+t+',v1='+createHmac('sha256',secretKey).update(String(t)+'.').update(s).digest('hex');
function setup(opts={}){
 const receipts=new Map(),calls=[];
 const h=createMembershipTestWebhookHandler({enabled:true,mode:'test',secret,now:()=>now,record:async row=>{
  calls.push(row);if(opts.failure)throw Error('Never echo provider/db errors');if(receipts.has(row.event_id))return false;
  receipts.set(row.event_id,row);return true;
 },...opts.config});
 const send=async (raw=JSON.stringify(fixture),header=sign(raw),headers={})=>h(new Request('https://fixture.example/webhook',{
  method:'POST',headers:{'content-type':'application/json',...(header==null?{}:{'stripe-signature':header}),...headers},body:raw}));
 return {send,calls,receipts};
}
test('disabled and non-test modes fail closed without reading or storing',async()=>{
 for(const config of [{enabled:false},{mode:'live'},{secret:null}]){
  const x=setup({config}); assert.equal((await x.send()).status,503);assert.equal(x.calls.length,0);
 }
});
test('unsigned, tampered, wrong signing key, stale/future, and malformed timestamp fail without storage',async()=>{
 const x=setup(),raw=JSON.stringify(fixture);
 for(const [body,header] of [[raw,null],[raw+' ',sign(raw)],[raw,sign(raw,now,'whsec_wrong_fixture')],
 [raw,sign(raw,now-301)],[raw,sign(raw,now+301)],[raw,'t=wat,v1='+'a'.repeat(64)],[raw,sign(raw)+',t='+now]]){
  assert.equal((await x.send(body,header)).status,400);
 }
 assert.equal(x.calls.length,0);
});
test('larger-than-limit raw body and excessive signature header are rejected',async()=>{
 const x=setup(),big=' '.repeat(262145),raw=JSON.stringify(fixture);
 assert.equal((await x.send(big)).status,413);
 assert.equal((await x.send(raw,sign(raw),{'content-length':'262145'})).status,413);
 assert.equal((await x.send(raw,sign(raw)+',v1='+'a'.repeat(1400))).status,400);
 assert.equal(x.calls.length,0);
});
test('a live event or live nested object never reaches the sandbox receipt ledger',async()=>{
 const x=setup();
 for(const event of [{...fixture,livemode:true},{...fixture,data:{object:{...fixture.data.object,livemode:true}}},{...fixture,account:'acct_fixture'}]){
  assert.equal((await x.send(JSON.stringify(event))).status,400);
 }
 assert.equal(x.calls.length,0);
});
test('accepts a rotating v1 header, stores minimal data once and acknowledges duplicate delivery',async()=>{
 const x=setup(),body=JSON.stringify(fixture),header='v1='+'0'.repeat(64)+','+sign(body)+',v0=ignored';
 assert.deepEqual(await (await x.send(body,header)).json(),{received:true,duplicate:false});
 assert.deepEqual(await (await x.send(body,header)).json(),{received:true,duplicate:true});
 assert.equal(x.receipts.size,1);
 assert.deepEqual([...x.receipts.values()][0],{event_id:'evt_fixture_1',event_type:'invoice.paid',stripe_created:now-5,stripe_object_id:'in_fixture_1'});
});
test('unsupported signed events are ignored, malformed allowlisted objects rejected, and storage outage is retryable',async()=>{
 const x=setup();
 assert.deepEqual(await (await x.send(JSON.stringify({...fixture,type:'payment_intent.created'}))).json(),{received:true,ignored:true});
 assert.equal((await x.send(JSON.stringify({...fixture,data:{object:{object:'invoice',id:'sub_wrong'}}}))).status,400);
 assert.equal(x.calls.length,0);
 const y=setup({failure:true}),r=await y.send();
 assert.equal(r.status,503);assert.deepEqual(await r.json(),{error:'receipt_unavailable'});
});
