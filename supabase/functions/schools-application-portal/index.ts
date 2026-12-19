import {createPortalHandler} from './handler.mjs';
import {applicationOrigin,isApplicationChallenge} from './origin.mjs';
const portalHost=applicationOrigin(Deno.env.get('SCHOOLS_TRACKED_APPLICATIONS_ORIGIN'));
const origin=portalHost?.origin??'';
const url=Deno.env.get('SUPABASE_URL')??'';
const service=Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')??'';
const school=Deno.env.get('SCHOOLS_TRACKED_APPLICATIONS_SCHOOL_ID')??'';
const turnstile=Deno.env.get('SCHOOLS_TRACKED_APPLICATIONS_TURNSTILE_SECRET')??'';
const mailKey=Deno.env.get('SCHOOLS_TRACKED_APPLICATIONS_MAIL_KEY')??'';
const sender=Deno.env.get('SCHOOLS_TRACKED_APPLICATIONS_FROM')??'';
const validId=(id:string)=>/^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$/i.test(id);
const validSchool=validId(school);
const enabled=Deno.env.get('SCHOOLS_TRACKED_APPLICATIONS_ENABLED')==='true'&&!!(service&&url&&turnstile&&mailKey&&sender)&&validSchool&&!!portalHost;
async function call(name:string,body:object){
 const result=await fetch(url+'/rest/v1/rpc/'+name,{method:'POST',headers:{apikey:service,Authorization:'Bearer '+service,'content-type':'application/json'},body:JSON.stringify(body),signal:AbortSignal.timeout(8000)});
 if(!result.ok)throw new Error('Request unavailable');
 return result.json();
}
async function acceptingAdmissions(){
 const state=await call('schools_public_admissions_state',{p_school_id:school});
 return state?.open===true;
}
async function publishedTargets(kind:string){
 const schoolResponse=await fetch(url+'/rest/v1/schools?'+new URLSearchParams({id:'eq.'+school,status:'eq.active',select:'slug',limit:'1'}),{
  headers:{apikey:service,Authorization:'Bearer '+service},signal:AbortSignal.timeout(7000),redirect:'error'});
 if(!schoolResponse.ok)throw new Error('School unavailable');
 const rows=await schoolResponse.json();
 const slug=Array.isArray(rows)?rows[0]?.slug:null;
 if(typeof slug!=='string'||!/^[a-z0-9]+(?:-[a-z0-9]+)*$/.test(slug))return [];
 if(kind==='admission'){
  if(!await acceptingAdmissions())return [];
  const response=await fetch(url+'/rest/v1/school_branches?'+new URLSearchParams({school_id:'eq.'+school,select:'id,name',order:'name.asc,id.asc',limit:'50'}),{
   headers:{apikey:service,Authorization:'Bearer '+service},signal:AbortSignal.timeout(7000),redirect:'error'});
  if(!response.ok)throw new Error('Branches unavailable');
  const branches=await response.json();
  if(!Array.isArray(branches))throw new Error('Branches unavailable');
  return branches.map((b:{id:string,name:string})=>({id:b.id,label:b.name}));
 }
 const result=await call('schools_public_careers',{p_school_slug:slug,p_action:'list',p_input:{}});
 return Array.isArray(result?.vacancies)?result.vacancies.map((v:{id:string,title:string})=>({id:v.id,label:v.title})):[];
}
async function publishedTarget(kind:string,target:string){
 return validId(target)&&(await publishedTargets(kind)).some(t=>t.id===target);
}
async function deliver({to,kind,applicationNumber,url:link,receipt}:{to:string,kind:string,applicationNumber:string,url:string,receipt?:boolean}){
 const category=kind==='job'?'job':'admission';
 const subject=receipt?'Your '+category+' application was received':applicationNumber?'Access your '+category+' application':'Verify your email to start your '+category+' application';
 const text=[subject,applicationNumber?'Application number: '+applicationNumber:'',
  'Open your private portal: '+link,'The link expires in 20 minutes and can only be used once.',
  applicationNumber?'If it expires, open '+origin+'/application-status.html and request a new link with this application number.':'If it expires, start again from the school website.',
  'If you did not request this, ignore this message.'].filter(Boolean).join('\n\n');
 const response=await fetch('https://api.resend.com/emails',{method:'POST',headers:{Authorization:'Bearer '+mailKey,'content-type':'application/json'},
  body:JSON.stringify({from:sender,to:[to],subject,text}),signal:AbortSignal.timeout(7000)});
 if(!response.ok)throw new Error('Delivery unavailable');
}
Deno.serve(createPortalHandler({
 origin,enabled,sendMail:deliver,
 async verifyChallenge(token:string){
  const r=await fetch('https://challenges.cloudflare.com/turnstile/v0/siteverify',{method:'POST',
   body:new URLSearchParams({secret:turnstile,response:token}),signal:AbortSignal.timeout(5000)});
  if(!r.ok)return false;
  const out=await r.json();
  return isApplicationChallenge(out,portalHost);
 },
 async rpc(action:string,p:{kind?:string,email?:string,applicationNumber?:string,contactType?:string,target?:string,token?:string,session?:string,step?:number,input?:Record<string,unknown>}){
  if(action==='options')return publishedTargets(p.kind??'');
  if(action==='begin'&&!await publishedTarget(p.kind??'',p.target??''))return null;
  if(action==='request-link'||action==='begin')return call('schools_portal_request_link',{p_school_id:school,p_kind:p.kind,p_email:p.email,
   p_reference:action==='begin'?null:p.applicationNumber,p_contact_type:action==='begin'?p.contactType:null,p_target:action==='begin'?p.target:null});
  if(action==='exchange')return call('schools_portal_exchange',{p_school_id:school,p_token:p.token});
  if(action==='status'){
   const active=await call('schools_portal_session_context',{p_school_id:school,p_kind:null,p_session:p.session});
   return active?{kind:active.kind,stage:active.stage,applicationNumber:active.application_number}:null;
  }
  if(['intake','admission-draft','admission-submit','job-submit'].includes(action)){
   const kind=action.startsWith('admission-')?'admission':action==='job-submit'?'job':null;
   const context=await call('schools_portal_session_context',{p_school_id:school,p_kind:kind,p_session:p.session});
   if(!context)return null;
   if(action==='intake')return {kind:context.kind,applicationNumber:context.application_number,
    target:context.target_id,contactType:context.contact_type,email:context.email,stage:context.stage};
   if(context.application_number&&action==='admission-draft')return null;
   const input=p.input??{};
   if(action==='admission-draft'){
    if(![0,1,2,3].includes(p.step??-1))return null;
    if(p.step===1&&input.applicant_type!==context.contact_type)return null;
    if(p.step===2&&input.branch_id!==context.target_id)return null;
    return call('schools_verified_admission_draft',{p_school_id:school,p_verified_email:context.email,
     p_intake_id:context.intake_id,p_step:p.step,p_input:input});
   }
   if(kind==='job'&&input.vacancy_id!==context.target_id)return null;
   if(kind==='admission'&&!context.application_number&&!await acceptingAdmissions())return null;
   const response=kind==='admission'?await call('schools_submit_verified_admission',
    {p_school_id:school,p_verified_email:context.email,p_intake_id:context.intake_id,p_input:input}):
    await call('schools_submit_verified_job_application',{p_school_id:school,p_session:p.session,p_vacancy_id:input.vacancy_id,
     p_name:input.name,p_message:input.message??'',p_pdf_base64:input.pdf_base64??null});
   const source=kind==='admission'?response?.reference:response?.application_id;
   if(typeof source!=='string')return null;
   const issued=await call('schools_portal_finalize',{p_school_id:school,p_kind:kind,p_session:p.session,p_source_id:source});
   return issued?{...issued,application_id:kind==='job'?source:undefined,reference:source}:null;
  }
  throw new Error('Unknown request');
 }
}));
