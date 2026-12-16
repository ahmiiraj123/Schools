import test from 'node:test';
import assert from 'node:assert/strict';
import {createHmac} from 'node:crypto';
import {createStripeSandbox,verifyStripeSignature} from './stripe-adapter.mjs';
import {sandboxFeeDependencies} from './supabase-adapter.mjs';

const signedAt = 1760000000;
const testFixtureSigningKey = 'whsec_fixture';
const quoteId = '12345678-1234-1234-1234-123456789012';
const sessionId = 'cs_test_EXAMPLE';
const returnUrl = 'https://schools.example/fees';
const hostedUrl = 'https://checkout.stripe.com/c/pay/' + sessionId;
const settings = {secretKey:'sk_test_fixture',webhookSecret:testFixtureSigningKey,
  successUrl:returnUrl,cancelUrl:returnUrl,allowedReturnUrls:[returnUrl],now:()=>signedAt*1000};
const session = {id:sessionId,mode:'payment',livemode:false,currency:'gbp',
  amount_total:2350,client_reference_id:quoteId,url:hostedUrl,status:'open',payment_status:'unpaid'};
const signedEvent = (event, stamp=signedAt) => {
 const body=Buffer.from(JSON.stringify(event));
 const digest=createHmac('sha256',testFixtureSigningKey).update(stamp+'.').update(body).digest('hex');
 return [body,'t='+stamp+',v1='+digest];
};
const event = {id:'evt_FIXTURE',type:'checkout.session.completed',livemode:false,data:{object:{id:sessionId}}};
test('authorizes by JWT-scoped quote, ignores client charge data, binds before redirect',async()=>{
  let writeFailed = false;
  const calls = [];
  const userClient={rpc:async(name,args)=>{
    assert.equal(name,'sandbox_fee_quote'); assert.deepEqual(args,{p_school:'schoolA',p_invoice:'invoiceA'});
    return {data:[{quote_id:quoteId,amount:2350,currency:'gbp',session_id:null}]};
  }};
  const serviceClient={rpc:async(name,args)=>{
    calls.push('bind'); assert.equal(name,'sandbox_fee_bind');
    assert.deepEqual(args,{p_quote:quoteId,p_session:sessionId}); return {data:!writeFailed};
  }};
  const adapter=createStripeSandbox({...settings,fetchImpl:async (url,request)=>{
    calls.push('provider');
    assert.equal(url,'https://api.stripe.com/v1/checkout/sessions');
    assert.equal(request.method,'POST'); assert.equal(request.redirect,'error'); assert.ok(request.signal);
    assert.equal(request.headers['Idempotency-Key'],'schools-sandbox-quote-'+quoteId);
    assert.equal(request.body.get('line_items[0][price_data][unit_amount]'),'2350');
    assert.equal(request.body.get('success_url'),returnUrl);
    return {ok:true,json:async()=>session};
  }});
  const deps=sandboxFeeDependencies({userClient,serviceClient});
  assert.deepEqual(await adapter.start({schoolId:'schoolA',invoiceId:'invoiceA',amount:1},deps),
    {sessionId,url:hostedUrl});
  assert.deepEqual(calls,['provider','bind']);
  writeFailed=true;
  await assert.rejects(()=>adapter.start({schoolId:'schoolA',invoiceId:'invoiceA'},deps),/could not be bound/);
});
test('signed paid sandbox delivery is fetched and reconciles scoped persisted amount',async()=>{
  const [raw,header]=signedEvent(event);
  let calls=0;
  const adapter=createStripeSandbox({...settings,fetchImpl:async(url)=>{
    assert.equal(url,'https://api.stripe.com/v1/checkout/sessions/'+sessionId);
    return {ok:true,json:async()=>({...session,status:'complete',payment_status:'paid',payment_intent:'pi_FIXTURE'})};
  }});
  const deps=sandboxFeeDependencies({userClient:{},serviceClient:{rpc:async(name,args)=>{
    calls++;
    if(name==='sandbox_fee_lookup') {
      assert.deepEqual(args,{p_quote:quoteId});
      return {data:[{id:quoteId,amount:2350,currency:'gbp',session_id:sessionId}]};
    }
    assert.equal(name,'sandbox_fee_reconcile');
    assert.deepEqual(args,{p_quote:quoteId,p_session:sessionId,p_event:'evt_FIXTURE',
      p_intent:'pi_FIXTURE',p_amount:2350,p_currency:'gbp',p_livemode:false});
    return {data:'recorded'};
  }}});
  assert.equal(await adapter.handleWebhook(raw,header,deps),'recorded');
  assert.equal(calls,2);
  await assert.rejects(()=>adapter.handleWebhook(Buffer.concat([raw,Buffer.from(' ')]),header,deps),/Invalid/);
  assert.equal(calls,2);
  assert.equal(await adapter.handleWebhook(...signedEvent({...event,livemode:true}),deps),null);
});
test('rejects live keys, unapproved returns, duplicate timestamp, and stale or future signatures',()=>{
  assert.throws(()=>createStripeSandbox({...settings,secretKey:'sk_live_fixture'}),/test key/);
  assert.throws(()=>createStripeSandbox({...settings,cancelUrl:'https://offsite.example/fees'}),/approved/);
  const [body,header]=signedEvent(event);
  assert.throws(()=>verifyStripeSignature(body,header+',t='+signedAt,testFixtureSigningKey,signedAt*1000),/Stale/);
  for (const offset of [-301,301]) {
    assert.throws(()=>verifyStripeSignature(body,header,testFixtureSigningKey,(signedAt+offset)*1000),/Stale/);
  }
});
