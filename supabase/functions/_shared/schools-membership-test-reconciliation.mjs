// Pure sandbox decision. Inputs must be server-fetched canonical Stripe projections,
// never accepted from the browser or borrowed from a webhook object's invoice fields.
const uuid=v=>typeof v==='string'&&/^[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}$/i.test(v);
const id=(v,prefix)=>typeof v==='string'&&v.startsWith(prefix)&&v.length>prefix.length&&/^[A-Za-z0-9_]{5,150}$/.test(v);
const instant=v=>Number.isSafeInteger(v)&&v>0&&v<=4102444800;
const money=v=>Number.isSafeInteger(v)&&v>0&&v<=1000000000000;
const invoiceEvents=new Set(['invoice.paid','invoice.payment_failed']);
const subscriptionEvents=new Set(['customer.subscription.created','customer.subscription.updated','customer.subscription.deleted']);
const knownStates=new Set(['active','canceled','incomplete','incomplete_expired','past_due','paused','trialing','unpaid']);
const review=reason=>({action:'manual_review',reason});
const no=reason=>({action:'no_change',reason});
const one=list=>list?.has_more===false&&Array.isArray(list.data)&&list.data.length===1?list.data[0]:null;
const periodRange=(s,e)=>instant(s)&&instant(e)&&e-s>=28*86400&&e-s<=31*86400;
const hasNullableInstant=x=>x===null||instant(x);
const invoiceKey=invoice=>'stripe_test:invoice:'+invoice;
const periodKey=(sub,start,end)=>'stripe_test:period:'+sub+':'+start+':'+end;
const logKeys=(items,validate)=>Array.isArray(items)&&items.length<=5000&&items.every(validate);
function validPrice(p,b){
 return p?.id===b.price_id&&p.livemode===false&&p.active===true&&p.type==='recurring'&&
  p.billing_scheme==='per_unit'&&p.unit_amount===b.amount_minor&&p.currency===b.currency.toLowerCase()&&
  p.recurring?.interval==='month'&&p.recurring.interval_count===1&&p.recurring.usage_type==='licensed';
}
export function recommendSandboxMembershipReconciliation(input){
 const {receipt,binding:b,subscription:s,invoice:i,state,as_of}=input??{};
 if(!instant(as_of)||!b||b.mode!=='test'||!uuid(b.school_id)||!uuid(b.plan_id)||!id(b.price_id,'price_')||
  !id(b.customer_id,'cus_')||!id(b.subscription_id,'sub_')||!money(b.amount_minor)||b.interval!=='month'||
  !/^[A-Z]{3}$/.test(b.currency??''))return review('invalid_sandbox_binding');
 if(!state||typeof state.manual_assignment_overlap!=='boolean'||!hasNullableInstant(state.paid_through)||
  !hasNullableInstant(state.last_verified_event_created)||!logKeys(state.seen_invoice_ids,x=>id(x,'in_'))||
  !logKeys(state.seen_period_keys,x=>typeof x==='string'&&/^stripe_test:period:sub_[A-Za-z0-9_]+:\d{1,10}:\d{1,10}$/.test(x)))
  return review('invalid_prior_entitlement_state');
 if(state.manual_assignment_overlap)return review('manual_assignment_overlap');
 if(!receipt||!id(receipt.event_id,'evt_')||!instant(receipt.stripe_created)||receipt.stripe_created>as_of+300||
  !(invoiceEvents.has(receipt.event_type)||subscriptionEvents.has(receipt.event_type)||
    receipt.event_type==='checkout.session.completed'))return no('unsupported_or_invalid_receipt');
 const delivery_order=state.last_verified_event_created!==null&&receipt.stripe_created<state.last_verified_event_created?'late':'current';
 if(receipt.event_type==='checkout.session.completed')return no('checkout_is_not_payment');
 if(!s||s.livemode!==false||s.id!==b.subscription_id||s.customer!==b.customer_id||
  s.metadata?.school_id!==b.school_id||s.metadata?.plan_id!==b.plan_id||
  !knownStates.has(s.status)||typeof s.cancel_at_period_end!=='boolean'||!hasNullableInstant(s.cancel_at))
  return review('subscription_binding_mismatch');
 if(subscriptionEvents.has(receipt.event_type)&&receipt.stripe_object_id!==s.id)return review('receipt_subscription_mismatch');
 const item=one(s.items);
 if(!item||item.quantity!==1||!validPrice(item.price,b))return review('subscription_terms_mismatch');
 if(!periodRange(s.current_period_start,s.current_period_end))return review('unsupported_monthly_period');
 const renewal=s.status==='canceled'?'ended':s.cancel_at_period_end?'cancel_at_period_end':s.cancel_at!==null?'scheduled_cancel':'active';
 const scheduled_cancellation_at=renewal==='cancel_at_period_end'?(s.cancel_at??s.current_period_end):s.cancel_at;
 const preserve=reason=>({action:'preserve_paid_through',reason,paid_through:state.paid_through,
  scheduled_cancellation_at,renewal,delivery_order});
 if(renewal==='ended')return preserve('subscription_ended');
 if(receipt.event_type==='invoice.payment_failed')return no('payment_failed');
 if(subscriptionEvents.has(receipt.event_type))return renewal!=='active'?preserve(renewal):no('subscription_update_only');
 if(s.status!=='active')return no('subscription_not_active');

 // A webhook may be delayed or its delivery order inverted. Only the canonical
 // latest invoice for this bound subscription and current period can recommend.
 if(!id(receipt.stripe_object_id,'in_')||!i||i.id!==receipt.stripe_object_id||s.latest_invoice!==i.id)
  return no('receipt_not_current_invoice');
 if(i.livemode!==false||i.customer!==b.customer_id||i.subscription!==b.subscription_id||i.currency!==b.currency.toLowerCase())
  return review('invoice_binding_mismatch');
 if(i.status!=='paid'||i.paid!==true||i.amount_remaining!==0)return no('invoice_unpaid');
 if(i.paid_out_of_band!==false||!id(i.payment_intent,'pi_')||i.collection_method!=='charge_automatically'||
  !['subscription_create','subscription_cycle'].includes(i.billing_reason))return review('unsupported_payment_source');
 if(state.seen_invoice_ids.includes(i.id))return no('invoice_already_seen');
 const line=one(i.lines);
 if(!line||line.type!=='subscription'||line.subscription!==b.subscription_id||line.proration!==false||
  line.quantity!==1||!validPrice(line.price,b)||line.amount!==b.amount_minor||i.amount_paid!==b.amount_minor||
  i.amount_due!==b.amount_minor||i.total!==b.amount_minor)return review('invoice_terms_mismatch');
 const {start,end}=line.period??{};
 if(start!==s.current_period_start||end!==s.current_period_end)return review('invoice_period_mismatch');
 if(as_of<start||as_of>=end)return no('outside_current_pay_period');
 if(scheduled_cancellation_at!==null&&scheduled_cancellation_at<end)return review('cancellation_conflicts_with_paid_period');
 const key=periodKey(s.id,start,end);
 if(state.seen_period_keys.includes(key))return no('period_already_funded');
 if(state.paid_through!==null&&end<=state.paid_through)return no('period_already_covered');
 if(state.paid_through!==null&&start<state.paid_through)return review('paid_period_overlaps');
 if(state.paid_through!==null&&start>state.paid_through)return review('paid_period_gap');
 return {action:'recommend_extension',reason:'verified_paid_period',period_start:start,period_end:end,
  invoice_id:i.id,invoice_key:invoiceKey(i.id),period_key:key,previous_paid_through:state.paid_through,
  subscription_id:s.id,school_id:b.school_id,plan_id:b.plan_id,delivery_order,renewal,scheduled_cancellation_at};
}
