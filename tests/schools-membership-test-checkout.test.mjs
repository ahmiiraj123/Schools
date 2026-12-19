import test from 'node:test';
import assert from 'node:assert/strict';
import {createMembershipTestCheckoutHandler} from '../supabase/functions/schools-membership-test-checkout/handler.mjs';
const a='10000000-0000-0000-0000-000000000001',school='20000000-0000-0000-0000-000000000001',plan='30000000-0000-0000-0000-000000000001',attempt='40000000-0000-0000-0000-000000000001';
const origin='https://test.example',valid={school_id:school,plan_id:plan,attempt_id:attempt};
const config={origin,supabaseUrl:'https://fixture.supabase.co',enabled:true,anonKey:'synthetic-anon',serviceKey:'synthetic-service',
 stripeTestKey:'sk_test_syntheticOnly'};
const price={id:'price_TestFixture',active:true,livemode:false,type:'recurring',billing_scheme:'per_unit',recurring:{interval:'month',interval_count:1,usage_type:'licensed'},currency:'gbp',unit_amount:5000};
const result=(x,status=200)=>new Response(JSON.stringify(x),{status,headers:{'content-type':'application/json'}});
function fixture(options={}){
 const calls=[];
 const handler=createMembershipTestCheckoutHandler({...config,...options.config},async(url,opts)=>{
  calls.push([url,opts]);
  if(url.endsWith('/schools_membership_test_checkout_actor'))return options.denied?result({},403):result({actor_id:a});
  if(url.endsWith('/schools_membership_test_checkout_price'))return options.noPlan?result({},400):result({price_id:price.id,amount_minor:5000,currency:'GBP'});
  if(url.endsWith('/prices/'+price.id))return result({...price,...options.price});
  if(url.endsWith('/checkout/sessions'))return result({id:'cs_test_fixture',mode:'subscription',livemode:false,
    url:'https://checkout.stripe.com/c/pay/cs_test_fixture#fixture',...options.session});
  throw Error('Unexpected mocked URL '+url);
 });
 const send=(b=valid,o=origin)=>handler(new Request('https://fixture.supabase.co/functions/v1/schools-membership-test-checkout',{
  method:'POST',headers:{origin:o,authorization:'Bearer test.fixture.identity','content-type':'application/json'},body:JSON.stringify(b)}));
 return {send,calls};
}
test('disabled, live key, wrong origin and caller-supplied price cannot reach Stripe or database',async()=>{
 for(const config of [{enabled:false},{stripeTestKey:'sk_live_syntheticOnly'}]){
  const x=fixture({config});assert.equal((await x.send()).status,503);assert.equal(x.calls.length,0);
 }
 const x=fixture();assert.equal((await x.send(valid,'https://other.example')).status,403);
 assert.equal((await x.send({...valid,price_id:'price_other'})).status,400);assert.equal(x.calls.length,0);
});
test('unverified owners or ineligible plans cannot reach Stripe',async()=>{
 for(const flag of ['denied','noPlan']){
  const x=fixture({[flag]:true});assert.equal((await x.send()).status,flag==='denied'?403:409);
  assert.equal(x.calls.some(([u])=>u.includes('stripe.com')),false);
 }
});
test('private approved sandbox Price must match amount, cadence, usage and mode',async()=>{
 for(const bad of [{livemode:true},{unit_amount:1},{active:false},{recurring:{interval:'year'}},{currency:'usd'}]){
  const x=fixture({price:bad});assert.equal((await x.send()).status,409);assert.equal(x.calls.length,3);
 }
});
test('checkout sends one scoped card subscription with stable provider idempotency and only returns hosted URL',async()=>{
 const x=fixture();const r=await x.send();assert.equal(r.status,200);assert.deepEqual(await r.json(),{checkout_url:'https://checkout.stripe.com/c/pay/cs_test_fixture#fixture'});
 assert.equal(x.calls[0][1].headers.authorization,'Bearer test.fixture.identity');
 assert.equal(x.calls[1][1].headers.authorization,'Bearer synthetic-service');
 assert.deepEqual(JSON.parse(x.calls[1][1].body),{p_actor:a,p_school_id:school,p_plan_id:plan});
 const form=new URLSearchParams(x.calls[3][1].body);
 assert.equal(form.get('mode'),'subscription');assert.equal(form.get('line_items[0][price]'),price.id);
 assert.equal(form.get('payment_method_types[0]'),'card');assert.equal(form.get('subscription_data[metadata][school_id]'),school);
 assert.equal(form.get('success_url'),origin+'/app?membership_checkout=test_return');
 await x.send();assert.equal(x.calls[3][1].headers['idempotency-key'],x.calls[7][1].headers['idempotency-key']);
});
test('rejects live and unexpected hosted session URLs',async()=>{
 for(const session of [{livemode:true},{id:'cs_live_fixture'},{url:'https://malicious.test/c/pay/cs_test_fixture'},{url:'https://checkout.stripe.com/c/pay/cs_test_other'}]){
  const x=fixture({session});assert.equal((await x.send()).status,502);
 }
});
