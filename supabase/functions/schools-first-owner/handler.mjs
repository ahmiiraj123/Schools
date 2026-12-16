const UUID=/^[a-f0-9]{8}(?:-[a-f0-9]{4}){3}-[a-f0-9]{12}$/i;
const EMAIL=/^[^\s@]+@[^\s@]+\.[^\s@]+$/u;
const CODES={invalid_request:400,not_authorized:403,mail_not_configured:503,existing_account:409,owner_already_assigned:409,
 invite_in_progress:409,invite_needs_review:409,temporarily_unavailable:503};
const allowedOrigin=value=>{
 try{
  const u=new URL(value);
  return u.protocol==='https:'&&u.origin===value&&!u.port&&/^(?:[a-z0-9-]+\.)+[a-z]{2,}$/.test(u.hostname)?u.origin:null;
 }catch{return null}
};
const safeRedirect=(value,origin)=>{
 try{
  const u=new URL(value);
  return u.origin===origin&&!u.username&&!u.password&&!u.search&&!u.hash&&/^\/(?:[a-z0-9-]+\/)*account(?:\.html)?$/i.test(u.pathname)?u.href:null;
 }catch{return null}
};
async function readSmallBody(req){
 if(!req.body||!/^(?:application\/json)(?:\s*;.*)?$/i.test(req.headers.get('content-type')??'')||Number(req.headers.get('content-length'))>2048)throw Error();
 const reader=req.body.getReader(), decoder=new TextDecoder('utf-8',{fatal:true});
 let count=0,text='';
 try{
  for(;;){
   const {done,value}=await reader.read(); if(done)break;
   count+=value.byteLength;if(count>2048)throw Error();
   text+=decoder.decode(value,{stream:true});
  }
  return JSON.parse(text+decoder.decode());
 }finally{void reader.cancel().catch(()=>{});reader.releaseLock()}
}
export function createHandler({supabaseUrl,anonKey,serviceKey,origin:configuredOrigin,redirectTo:configuredRedirect,sendingEnabled=false,fetcher=fetch}){
 const origin=allowedOrigin(configuredOrigin),redirectTo=safeRedirect(configuredRedirect,origin);
 const validProject=/^https:\/\/[a-z0-9]+\.supabase\.co$/.test(supabaseUrl??'');
 const fixed={'cache-control':'no-store','x-content-type-options':'nosniff','referrer-policy':'no-referrer','vary':'Origin'};
 const cors=origin?{...fixed,'access-control-allow-origin':origin,'access-control-allow-headers':'authorization, apikey, content-type','access-control-allow-methods':'POST, OPTIONS'}:fixed;
 const response=(code,headers=cors)=>Response.json({code},{status:CODES[code]??503,headers});
 const platform=async(path,{key=serviceKey,token=serviceKey,body}={})=>{
  const r=await fetcher(supabaseUrl+path,{method:'POST',headers:{apikey:key,authorization:'Bearer '+token,'content-type':'application/json'},
   body:JSON.stringify(body??{}),redirect:'error',cache:'no-store',signal:AbortSignal.timeout(12000)});
  return {status:r.status,ok:r.ok,data:r.ok?await r.json():null};
 };
 return async req=>{
  if(!origin)return response('mail_not_configured',fixed);
  if(req.headers.get('origin')!==origin)return response('not_authorized',fixed);
  if(req.method==='OPTIONS')return new Response(null,{status:204,headers:cors});
  if(req.method!=='POST')return response('invalid_request');
  const authorization=req.headers.get('authorization')??'';
  if(!/^Bearer [A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$/.test(authorization)||authorization.length>6000)return response('not_authorized');
  let payload;
  try{payload=await readSmallBody(req)}catch{return response('invalid_request')}
  const school=payload?.school_id,email=typeof payload?.owner_email==='string'?payload.owner_email.trim().toLowerCase():'';
  if(typeof school!=='string'||!UUID.test(school)||email.length>254||!EMAIL.test(email)||Object.keys(payload).some(k=>k!=='school_id'&&k!=='owner_email'))return response('invalid_request');
  if(!validProject||!anonKey||!serviceKey)return response('mail_not_configured');
  let actor;
  try{
   const who=await platform('/rest/v1/rpc/schools_first_owner_invite_actor',{key:anonKey,token:authorization.slice(7)});
   if(who.status===401||who.status===403)return response('not_authorized');
   if(!who.ok||!UUID.test(who.data??''))return response('temporarily_unavailable');
   actor=who.data;
  }catch{return response('temporarily_unavailable')}
  if(!sendingEnabled||!redirectTo)return response('mail_not_configured');
  const accepted=()=>Response.json({status:'invite_requested',school_id:school,email},{status:201,headers:cors});
  let claim;
  try{
   const reservation=await platform('/rest/v1/rpc/schools_first_owner_invite_reserve',{body:{p_school_id:school,p_email:email,p_actor_id:actor}});
   if(!reservation.ok)return response('temporarily_unavailable');
   claim=reservation.data;
   if(claim?.code==='invite_requested')return accepted();
   if(claim?.code!=='reserved'||!UUID.test(claim?.request_id??''))return response(Object.hasOwn(CODES,claim?.code)?claim.code:'temporarily_unavailable');
  }catch{return response('temporarily_unavailable')}
  let userId=null;
  try{
   const invite=await platform('/auth/v1/invite?redirect_to='+encodeURIComponent(redirectTo),{body:{email,data:{schools_first_owner_nonce:claim.request_id}}});
   const user=invite.data?.user??invite.data;
   if(invite.ok&&UUID.test(user?.id??'')&&typeof user.email==='string'&&user.email.toLowerCase()===email)userId=user.id;
  }catch{ /* Network or sender ambiguity is held for review; never send a second invite. */ }
  try{
   const final=await platform('/rest/v1/rpc/schools_first_owner_invite_finish',
    {body:{p_request_id:claim.request_id,p_school_id:school,p_auth_user_id:userId}});
   if(userId&&final.ok&&final.data?.code==='invite_requested')return accepted();
  }catch{ /* A same-address recheck is idempotent and returns success if the commit completed. */ }
  return response('invite_needs_review');
 };
}
