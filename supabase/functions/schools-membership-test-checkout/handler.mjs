const uuid=v=>typeof v==='string'&&/^[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}$/i.test(v);
const testKey=v=>typeof v==='string'&&/^(?:sk|rk)_test_[A-Za-z0-9_]{8,200}$/.test(v);
const stripePrice=v=>typeof v==='string'&&/^price_[A-Za-z0-9]{1,120}$/.test(v);
const httpsOrigin=v=>{try{const u=new URL(v);return u.protocol==='https:'&&u.origin===v?v:null;}catch{return null;}};
async function boundedBody(req){
 const reader=req.body?.getReader();if(!reader)throw Error('Missing body');
 const decoder=new TextDecoder('utf-8',{fatal:true});let bytes=0,raw='';
 try{
  for(;;){const {done,value}=await reader.read();if(done)break;bytes+=value.byteLength;
   if(bytes>2048){void reader.cancel().catch(()=>{});throw Error('Oversized body');}
   raw+=decoder.decode(value,{stream:true});
  }
  return JSON.parse(raw+decoder.decode());
 }finally{reader.releaseLock();}
}
const errorResponse={not_found:404,invalid_request:400,not_authorized:403,checkout_disabled:503,plan_unavailable:409,checkout_unavailable:502};
export function createMembershipTestCheckoutHandler(config={},fetcher=fetch){
 const origin=httpsOrigin(config.origin),supabase=httpsOrigin(config.supabaseUrl);
 const headers={'content-type':'application/json','cache-control':'no-store','vary':'Origin'};
 const cors=origin?{'access-control-allow-origin':origin,'access-control-allow-methods':'POST, OPTIONS',
  'access-control-allow-headers':'authorization, apikey, content-type'}:{};
 const response=(status,body,allow=false)=>new Response(body?JSON.stringify(body):null,{status,headers:{...headers,...(allow?cors:{})}});
 const fail=(code,allow=true)=>response(errorResponse[code],{error:code},allow);
 const jsonRpc=(name,body,token,key)=>fetcher(supabase+'/rest/v1/rpc/'+name,{method:'POST',redirect:'error',
   headers:{apikey:key,authorization:'Bearer '+token,'content-type':'application/json'},body:JSON.stringify(body)});
 const stripeHeaders={authorization:'Bearer '+(config.stripeTestKey??''),'stripe-version':'2024-06-20'};
 return async req=>{
  if(!origin||req.headers.get('origin')!==origin)return fail('not_authorized',false);
  if(req.method==='OPTIONS')return response(204,null,true);
  if(req.method!=='POST')return fail('not_found');
  if(config.enabled!==true||!supabase||!config.anonKey||!config.serviceKey||!testKey(config.stripeTestKey))return fail('checkout_disabled');
  const bearer=req.headers.get('authorization')??'';
  if(!/^Bearer [A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$/.test(bearer)||bearer.length>6500)return fail('not_authorized');
  if(!/^application\/json(?:;|$)/i.test(req.headers.get('content-type')??''))return fail('invalid_request');
  let body;
  try{
   if(Number(req.headers.get('content-length'))>2048)return fail('invalid_request');
   body=await boundedBody(req);
  }catch{return fail('invalid_request');}
  if(!body||Array.isArray(body)||typeof body!=='object'||Object.keys(body).sort().join(',')!=='attempt_id,plan_id,school_id'||
   ![body.attempt_id,body.plan_id,body.school_id].every(uuid))return fail('invalid_request');
  const [school,plan,attempt]=[body.school_id,body.plan_id,body.attempt_id].map(s=>s.toLowerCase());
  try{
   const actorRes=await jsonRpc('schools_membership_test_checkout_actor',{p_school_id:school},bearer.slice(7),config.anonKey);
   if([401,403].includes(actorRes.status))return fail('not_authorized');
   if(!actorRes.ok)return fail('checkout_unavailable');
   const actor=(await actorRes.json())?.actor_id;if(!uuid(actor))return fail('not_authorized');
   const planRes=await jsonRpc('schools_membership_test_checkout_price',{p_actor:actor,p_school_id:school,p_plan_id:plan},config.serviceKey,config.serviceKey);
   if([400,401,403,404].includes(planRes.status))return fail('plan_unavailable');
   if(!planRes.ok)return fail('checkout_unavailable');
   const mapped=await planRes.json();
   if(!stripePrice(mapped?.price_id)||!Number.isSafeInteger(mapped.amount_minor)||mapped.amount_minor<=0||!(/^[A-Z]{3}$/).test(mapped.currency??''))
    return fail('plan_unavailable');
   const priceRes=await fetcher('https://api.stripe.com/v1/prices/'+mapped.price_id,{headers:stripeHeaders,redirect:'error'});
   if(!priceRes.ok)return fail('checkout_unavailable');
   const price=await priceRes.json();
   if(price?.id!==mapped.price_id||price.livemode!==false||price.active!==true||price.type!=='recurring'||
    price.billing_scheme!=='per_unit'||price.recurring?.usage_type!=='licensed'||price.recurring?.interval!=='month'||
    price.recurring?.interval_count!==1||price.currency!==mapped.currency.toLowerCase()||price.unit_amount!==mapped.amount_minor)
    return fail('plan_unavailable');
   const form=new URLSearchParams({mode:'subscription','payment_method_types[0]':'card','line_items[0][price]':mapped.price_id,
    'line_items[0][quantity]':'1',success_url:origin+'/app?membership_checkout=test_return',cancel_url:origin+'/app?membership_checkout=test_cancel',
    client_reference_id:school});
   for(const [k,v] of Object.entries({school_id:school,plan_id:plan,attempt_id:attempt})){
    form.set('metadata['+k+']',v);form.set('subscription_data[metadata]['+k+']',v);
   }
   const sessionRes=await fetcher('https://api.stripe.com/v1/checkout/sessions',{method:'POST',redirect:'error',headers:{
    ...stripeHeaders,'content-type':'application/x-www-form-urlencoded','idempotency-key':'schools-test:'+school+':'+plan+':'+attempt},body:form.toString()});
   if(!sessionRes.ok)return fail('checkout_unavailable');
   const session=await sessionRes.json();
   if(session?.livemode!==false||session.mode!=='subscription'||!/^cs_test_[A-Za-z0-9_]+$/.test(session.id??''))return fail('checkout_unavailable');
   const checkout=new URL(session.url);
   if(checkout.origin!=='https://checkout.stripe.com'||checkout.username||checkout.password||
    checkout.pathname!=='/c/pay/'+session.id)return fail('checkout_unavailable');
   return response(200,{checkout_url:checkout.href},true);
  }catch{return fail('checkout_unavailable');}
 };
}
