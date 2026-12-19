import test from 'node:test';
import assert from 'node:assert/strict';
import {recommendSandboxMembershipReconciliation} from '../supabase/functions/_shared/schools-membership-test-reconciliation.mjs';
const priorStart=1796083200,start=1798761600,end=1801440000,school='10000000-0000-0000-0000-000000000001',plan='20000000-0000-0000-0000-000000000001';
const price={id:'price_sandboxFixture',livemode:false,active:true,type:'recurring',billing_scheme:'per_unit',currency:'gbp',unit_amount:5000,recurring:{interval:'month',interval_count:1,usage_type:'licensed'}};
const fixture=()=>({
 as_of:start+600,
 receipt:{event_id:'evt_receipt',event_type:'invoice.paid',stripe_created:start+100,stripe_object_id:'in_fixture'},
 binding:{mode:'test',school_id:school,plan_id:plan,price_id:price.id,customer_id:'cus_fixture',subscription_id:'sub_fixture',currency:'GBP',amount_minor:5000,interval:'month'},
 state:{manual_assignment_overlap:false,paid_through:start,last_verified_event_created:start-500,seen_invoice_ids:[],seen_period_keys:[]},
 subscription:{id:'sub_fixture',customer:'cus_fixture',livemode:false,status:'active',metadata:{school_id:school,plan_id:plan},
  current_period_start:start,current_period_end:end,latest_invoice:'in_fixture',cancel_at_period_end:false,cancel_at:null,
  items:{has_more:false,data:[{id:'si_fixture',quantity:1,price:structuredClone(price)}]}},
 invoice:{id:'in_fixture',customer:'cus_fixture',subscription:'sub_fixture',livemode:false,currency:'gbp',status:'paid',
  amount_paid:5000,amount_due:5000,amount_remaining:0,total:5000,paid:true,paid_out_of_band:false,
  payment_intent:'pi_fixture',collection_method:'charge_automatically',billing_reason:'subscription_cycle',
  lines:{has_more:false,data:[{id:'il_fixture',type:'subscription',subscription:'sub_fixture',quantity:1,price:structuredClone(price),
   period:{start,end},amount:5000,proration:false}]}}
});
test('recommends exactly the verified paid canonical monthly period with both deterministic keys and no input mutation',()=>{
 const x=fixture(),before=structuredClone(x),r=recommendSandboxMembershipReconciliation(x);
 assert.deepEqual(x,before);
 assert.deepEqual(r,{action:'recommend_extension',reason:'verified_paid_period',period_start:start,period_end:end,
  invoice_id:'in_fixture',invoice_key:'stripe_test:invoice:in_fixture',period_key:'stripe_test:period:sub_fixture:'+start+':'+end,
  previous_paid_through:start,subscription_id:'sub_fixture',school_id:school,plan_id:plan,
  delivery_order:'current',renewal:'active',scheduled_cancellation_at:null});
 assert.deepEqual(recommendSandboxMembershipReconciliation(x),r);
});
test('deduplicates invoice and subscription period separately, and does not shorten or reuse paid-through',()=>{
 const x=fixture(),g=recommendSandboxMembershipReconciliation(x);
 x.state.seen_invoice_ids=['in_fixture'];assert.equal(recommendSandboxMembershipReconciliation(x).reason,'invoice_already_seen');
 x.state.seen_invoice_ids=[];x.state.seen_period_keys=[g.period_key];assert.equal(recommendSandboxMembershipReconciliation(x).reason,'period_already_funded');
 x.state.seen_period_keys=[];x.state.paid_through=end;assert.equal(recommendSandboxMembershipReconciliation(x).reason,'period_already_covered');
 x.state.paid_through=start+1;assert.equal(recommendSandboxMembershipReconciliation(x).reason,'paid_period_overlaps');
});
test('late delivery is not authoritative: old invoice cannot replace current, but a delayed matching canonical invoice is usable',()=>{
 const x=fixture();x.state.last_verified_event_created=start+500;
 assert.equal(recommendSandboxMembershipReconciliation(x).delivery_order,'late');
 assert.equal(recommendSandboxMembershipReconciliation(x).action,'recommend_extension');
 x.receipt.stripe_object_id='in_previous';assert.equal(recommendSandboxMembershipReconciliation(x).reason,'receipt_not_current_invoice');
 x.receipt.stripe_object_id='in_fixture';x.subscription.latest_invoice='in_newer';
 assert.equal(recommendSandboxMembershipReconciliation(x).action,'no_change');
});
test('failed or unpaid invoices cannot extend access, and invalid periods fail closed',()=>{
 const x=fixture();x.receipt.event_type='invoice.payment_failed';assert.equal(recommendSandboxMembershipReconciliation(x).reason,'payment_failed');
 x.receipt.event_type='invoice.paid';x.invoice.amount_remaining=1;assert.equal(recommendSandboxMembershipReconciliation(x).reason,'invoice_unpaid');
 x.invoice.amount_remaining=0;x.invoice.lines.data[0].period.start=priorStart;assert.equal(recommendSandboxMembershipReconciliation(x).reason,'invoice_period_mismatch');
});
test('exact sandbox account/entity/plan, monthly Price terms, line amount and manual-overlap guards fail closed',()=>{
 const mutations=[
  x=>x.binding.mode='live',x=>x.subscription.livemode=true,x=>x.invoice.livemode=true,x=>x.subscription.customer='cus_other',
  x=>x.invoice.customer='cus_other',x=>x.invoice.subscription='sub_other',x=>x.subscription.metadata.school_id=plan,
  x=>x.subscription.metadata.plan_id=school,x=>x.subscription.items.data[0].price.recurring.interval='year',
  x=>x.subscription.items.data[0].price.currency='usd',x=>x.invoice.lines.data[0].price.id='price_other',
  x=>x.invoice.lines.data[0].proration=true,x=>x.invoice.paid_out_of_band=true,x=>x.invoice.payment_intent=null,x=>x.invoice.total+=1,x=>x.invoice.lines.has_more=true,x=>x.state.manual_assignment_overlap=true
 ];
 for(const mutate of mutations){const x=fixture();mutate(x);assert.notEqual(recommendSandboxMembershipReconciliation(x).action,'recommend_extension');}
 const x=fixture();x.state.manual_assignment_overlap=true;
 assert.equal(recommendSandboxMembershipReconciliation(x).reason,'manual_assignment_overlap');
});
test('scheduled cancellation preserves already paid time and only allows a valid current paid period through cancellation',()=>{
 const x=fixture();x.receipt.event_type='customer.subscription.updated';x.receipt.stripe_object_id='sub_fixture';
 x.state.paid_through=end;x.subscription.cancel_at_period_end=true;x.subscription.cancel_at=end;
 assert.deepEqual(recommendSandboxMembershipReconciliation(x),{action:'preserve_paid_through',reason:'cancel_at_period_end',
  paid_through:end,scheduled_cancellation_at:end,renewal:'cancel_at_period_end',delivery_order:'current'});
 x.receipt.event_type='invoice.paid';x.receipt.stripe_object_id='in_fixture';x.state.paid_through=start;
 assert.equal(recommendSandboxMembershipReconciliation(x).period_end,end);
 assert.equal(recommendSandboxMembershipReconciliation(x).renewal,'cancel_at_period_end');
 x.subscription.cancel_at=end-1;assert.equal(recommendSandboxMembershipReconciliation(x).reason,'cancellation_conflicts_with_paid_period');
 x.subscription.status='canceled';x.state.paid_through=end;
 const r=recommendSandboxMembershipReconciliation(x);assert.equal(r.action,'preserve_paid_through');assert.equal(r.paid_through,end);
});

test('a checkout return is not entitlement, and canonical period gaps or future coverage need review instead',()=>{
 const x=fixture();x.receipt.event_type='checkout.session.completed';x.receipt.stripe_object_id='cs_test_fixture';
 assert.equal(recommendSandboxMembershipReconciliation(x).reason,'checkout_is_not_payment');
 x.receipt.event_type='invoice.paid';x.receipt.stripe_object_id='in_fixture';x.state.paid_through=null;
 assert.equal(recommendSandboxMembershipReconciliation(x).action,'recommend_extension');
 x.state.paid_through=priorStart;assert.equal(recommendSandboxMembershipReconciliation(x).reason,'paid_period_gap');
 x.state.paid_through=start;x.as_of=end;assert.equal(recommendSandboxMembershipReconciliation(x).reason,'outside_current_pay_period');
});

test('missing or null canonical input returns a safe review recommendation',()=>{
 for(const src of [undefined,null,{}])assert.deepEqual(recommendSandboxMembershipReconciliation(src),{action:'manual_review',reason:'invalid_sandbox_binding'});
});
