const ORIGIN='https://schools-workspace-live.pages.dev';
const PRODUCTION_PROJECT='https://rjtqpzdybheyvbobelml.supabase.co';
const SYNTHETIC_EMAIL=/^[a-z0-9][a-z0-9._+-]{0,60}@example\.invalid$/;
const UUID=/^[a-f0-9]{8}(?:-[a-f0-9]{4}){3}-[a-f0-9]{12}$/i;
const EMAIL=/^[^\s@]+@[^\s@]+\.[^\s@]+$/u;
const staff=new Set(['principal','vice_principal','administrator','receptionist','accountant','hr_manager','teacher','librarian','transport_manager','driver','exam_officer','support_staff','nurse']);
const errors={invalid_request:400,not_authorized:403,mail_not_configured:503,guardian_already_linked:409,hire_membership_review:409,invite_in_progress:409,invite_needs_review:409,temporarily_unavailable:503};
const fixed={'cache-control':'no-store','x-content-type-options':'nosniff','referrer-policy':'no-referrer','vary':'Origin'};
const originHeaders=origin=>({...fixed,'access-control-allow-origin':origin,'access-control-allow-headers':'authorization, apikey, content-type','access-control-allow-methods':'POST, OPTIONS'});

async function read(req){
 if(!req.body||!/^application\/json(?:\s*;.*)?$/i.test(req.headers.get('content-type')??'')||Number(req.headers.get('content-length'))>2048)throw Error();
 const source=req.body.getReader(),decoder=new TextDecoder('utf-8',{fatal:true});let len=0,text='';
 try{
   for(;;){const {done,value}=await source.read();if(done)break;len+=value.byteLength;
     if(len>2048)throw Error();text+=decoder.decode(value,{stream:true});}
   return JSON.parse(text+decoder.decode());
 }finally{void source.cancel().catch(()=>{});source.releaseLock();}
}
export function createOnboardingInviteHandler({supabaseUrl,anonKey,serviceKey,sendingEnabled=false,authCallbackReady=false,hiringStage=null,fetcher=fetch}={}){
 const validProject=/^https:\/\/[a-z0-9]+\.supabase\.co$/.test(supabaseUrl??'');
 let configuredStage=null;
 try{
  const site=new URL(hiringStage?.origin);
  if(hiringStage.enabled===true&&hiringStage.callbackReady===true&&hiringStage.project===supabaseUrl&&
   supabaseUrl!==PRODUCTION_PROJECT&&validProject&&site.protocol==='https:'&&site.origin===hiringStage.origin&&
   site.origin!==ORIGIN&&site.hostname.endsWith('.test'))configuredStage=site.origin;
 }catch{/* The synthetic route remains disabled on missing or bad configuration. */}
 async function backend(path,{key=serviceKey,token=serviceKey,body}={}){
   const r=await fetcher(supabaseUrl+path,{method:'POST',headers:{apikey:key,authorization:'Bearer '+token,'content-type':'application/json'},
    body:JSON.stringify(body??{}),redirect:'error',cache:'no-store',signal:AbortSignal.timeout(12000)});
   const data=r.ok?await r.json():null;return {ok:r.ok,status:r.status,data};
 }
 return async req=>{
   const origin=req.headers.get('origin'),synthetic=!!configuredStage&&origin===configuredStage;
   const cors=originHeaders(synthetic?configuredStage:ORIGIN);
   const response=(code,headers=cors)=>Response.json({code},{status:errors[code]??503,headers});
   if(origin!==ORIGIN&&!synthetic)return response('not_authorized',fixed);
   if(req.method==='OPTIONS')return new Response(null,{status:204,headers:cors});
   if(req.method!=='POST')return response('invalid_request');
   if((!synthetic&&(sendingEnabled!==true||authCallbackReady!==true))||!validProject||!anonKey||!serviceKey)
     return response('mail_not_configured');
   const authorization=req.headers.get('authorization')??'';
   if(!/^Bearer [A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$/.test(authorization)||authorization.length>6000)return response('not_authorized');
   let p;
   try{p=await read(req);}catch{return response('invalid_request');}
   if(!p||typeof p!=='object'||Array.isArray(p))return response('invalid_request');
   let email=typeof p.email==='string'?p.email.trim().toLowerCase():'';
   const kind=p.kind, school=p.school_id, student=kind==='student'||kind==='guardian'?p.student_id:null;
   const role=kind==='student'?'student':kind==='guardian'?'parent':p.role;
   const keys=Object.keys(p).sort().join(',');
   const hiring=kind==='hire';
   if(!UUID.test(school??''))return response('invalid_request');
   if(synthetic&&!hiring)return response('invalid_request');
   if(hiring){
     if(!synthetic)return response('mail_not_configured');
     if(!UUID.test(p.application_id??'')||keys!=='application_id,kind,school_id')return response('invalid_request');
   }else if(!EMAIL.test(email)||email.length>254||/[\x00-\x1f\x7f]/.test(email)||
      (kind==='student'&&(!UUID.test(student??'')||keys!=='email,kind,school_id,student_id'))||
      (kind==='guardian'&&(!UUID.test(student??'')||p.verified!==true||keys!=='email,kind,school_id,student_id,verified'))||
      (kind==='staff'&&(!staff.has(role)||keys!=='email,kind,role,school_id'))||
      (kind!=='staff'&&kind!=='student'&&kind!=='guardian'))return response('invalid_request');
   let actor;
   try{
     const who=await backend('/rest/v1/rpc/schools_onboarding_invite_actor',
        {key:anonKey,token:authorization.slice(7),body:{p_school_id:school}});
     if([401,403].includes(who.status))return response('not_authorized');
     if(!who.ok||!UUID.test(who.data??''))return response('temporarily_unavailable');
     actor=who.data;
   }catch{return response('temporarily_unavailable');}
   let claim;
   try{
     const reservation=hiring
       ?await backend('/rest/v1/rpc/schools_reserve_synthetic_recruitment_hire',{body:{p_actor_id:actor,p_school_id:school,p_application_id:p.application_id}})
       :await backend('/rest/v1/rpc/schools_onboarding_invite_reserve',{body:{
          p_actor_id:actor,p_school_id:school,p_kind:kind,p_email:email,p_role:role,p_student_id:student,
        }});
     if(!reservation.ok)return response('temporarily_unavailable');
     claim=reservation.data;
     if(hiring&&claim?.code==='hire_already_approved')
       return Response.json({status:'hire_already_approved'},{status:200,headers:cors});
     if(hiring&&claim?.code==='reserved'){
       email=typeof claim.email==='string'?claim.email:'';
       if(!SYNTHETIC_EMAIL.test(email))return response('invite_needs_review');
     }
     if(claim?.code!=='reserved'||!UUID.test(claim?.invite_id??'')||!['new','existing'].includes(claim?.mail_kind))
       return response(Object.hasOwn(errors,claim?.code)?claim.code:'temporarily_unavailable');
   }catch{return response('temporarily_unavailable');}
   const callback=(synthetic?configuredStage:ORIGIN)+'/account';
   let authId=null, submitted=false;
   try{
     if(claim.mail_kind==='existing'){
       const sent=await backend('/auth/v1/otp?redirect_to='+encodeURIComponent(callback),
         {key:anonKey,token:anonKey,body:{email,create_user:false}});
       submitted=sent.ok;
     }else{
       const sent=await backend('/auth/v1/invite?redirect_to='+encodeURIComponent(callback),{body:{email}});
       const user=sent.data?.user??sent.data;
       if(sent.ok&&UUID.test(user?.id??'')&&String(user.email??'').trim().toLowerCase()===email){
         authId=user.id;submitted=true;
       }
     }
   }catch{ /* Keep ambiguous results in review; never retry sending automatically. */ }
   try{
     const finish=await backend('/rest/v1/rpc/schools_onboarding_invite_finish',{body:{
       p_invite_id:claim.invite_id,p_auth_user_id:authId,p_provider_submitted:submitted,
     }});
     if(submitted&&finish.ok&&finish.data===true)
       return Response.json({status:'invite_requested'},{status:201,headers:cors});
   }catch{ /* Reserved or review state remains fail-closed. */ }
   return response('invite_needs_review');
 };
}
