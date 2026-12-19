const LIMIT=256*1024,TOLERANCE=300;
const approved=new Map([
 ['checkout.session.completed',['checkout.session','cs_test_']],
 ['invoice.paid',['invoice','in_']],
 ['invoice.payment_failed',['invoice','in_']],
 ['customer.subscription.created',['subscription','sub_']],
 ['customer.subscription.updated',['subscription','sub_']],
 ['customer.subscription.deleted',['subscription','sub_']],
]);
const identifier=v=>typeof v==='string'&&/^[A-Za-z0-9_]{5,150}$/.test(v);
const object=v=>!!v&&typeof v==='object'&&!Array.isArray(v);
const encoder=new TextEncoder();
const json=(status,body)=>new Response(JSON.stringify(body),{status,headers:{
 'content-type':'application/json','cache-control':'no-store'
}});
const fail=(status,error)=>json(status,{error});
function signatureParts(raw){
 if(!raw||raw.length>1024)return null;
 let time=null;
 const digests=[];
 for(const component of raw.split(',')){
  const [name,value,...extra]=component.trim().split('=');
  if(extra.length)return null;
  if(name==='t'){
   if(time!==null||!/^\d{1,10}$/.test(value??''))return null;
   time=Number(value);
  }else if(name==='v1'){
   if(!/^[a-fA-F0-9]{64}$/.test(value??'')||digests.length>=8)return null;
   digests.push(Uint8Array.from(value.match(/../g),pair=>parseInt(pair,16)));
  }
 }
 return time!==null&&digests.length?{time,digests}:null;
}
async function rawBytes(req){
 if(Number(req.headers.get('content-length'))>LIMIT)return null;
 const reader=req.body?.getReader();
 if(!reader)return new Uint8Array();
 let n=0;
 const parts=[];
 try{
  for(;;){
   const {done,value}=await reader.read();
   if(done)break;
   n+=value.byteLength;
   if(n>LIMIT){void reader.cancel().catch(()=>{});return null;}
   parts.push(value);
  }
  const bytes=new Uint8Array(n);let offset=0;
  for(const part of parts){bytes.set(part,offset);offset+=part.byteLength;}
  return bytes;
 }finally{reader.releaseLock();}
}
async function verifiedBytes(secret,signature,body){
 const key=await crypto.subtle.importKey('raw',encoder.encode(secret),{name:'HMAC',hash:'SHA-256'},false,['verify']);
 const prefix=encoder.encode(String(signature.time)+'.'),signed=new Uint8Array(prefix.length+body.length);
 signed.set(prefix);signed.set(body,prefix.length);
 for(const digest of signature.digests)if(await crypto.subtle.verify('HMAC',key,digest,signed))return true;
 return false;
}
export function createMembershipTestWebhookHandler({enabled=false,mode,secret,record,now=()=>Math.floor(Date.now()/1000)}={}){
 return async req=>{
  if(req.method!=='POST')return fail(405,'method_not_allowed');
  if(enabled!==true||mode!=='test'||!/^whsec_[A-Za-z0-9_]{8,200}$/.test(secret??'')||
    typeof record!=='function')return fail(503,'webhook_disabled');
  if(!/^application\/json(?:;|$)/i.test(req.headers.get('content-type')??''))return fail(415,'unsupported_media_type');
  if(Number(req.headers.get('content-length'))>LIMIT)return fail(413,'body_too_large');
  const signature=signatureParts(req.headers.get('stripe-signature'));
  const time=now();
  if(!signature||!Number.isSafeInteger(time)||Math.abs(time-signature.time)>TOLERANCE)return fail(400,'invalid_signature');
  let body,event;
  try{
   body=await rawBytes(req);
   if(!body)return fail(413,'body_too_large');
   if(!(await verifiedBytes(secret,signature,body)))return fail(400,'invalid_signature');
   event=JSON.parse(new TextDecoder('utf-8',{fatal:true}).decode(body));
  }catch{return fail(400,'invalid_event');}
  // Direct Sandbox account events only; Connect or organisation routing requires a separately approved binding.
  if(!object(event)||event.object!=='event'||event.livemode!==false||event.account!=null||event.context!=null||
    !identifier(event.id)||!event.id.startsWith('evt_')||typeof event.type!=='string'||
    !Number.isSafeInteger(event.created)||event.created<1||event.created>4102444800)return fail(400,'invalid_event');
  const allowed=approved.get(event.type);
  if(!allowed)return json(200,{received:true,ignored:true});
  const providerObject=event.data?.object;
  if(!object(providerObject)||providerObject.livemode!==false||providerObject.object!==allowed[0]||
    !identifier(providerObject.id)||!providerObject.id.startsWith(allowed[1]))return fail(400,'invalid_event');
  try{
   const created=await record({event_id:event.id,event_type:event.type,stripe_created:event.created,stripe_object_id:providerObject.id});
   if(typeof created!=='boolean')return fail(503,'receipt_unavailable');
   return json(200,{received:true,duplicate:!created});
  }catch{return fail(503,'receipt_unavailable');}
 };
}
