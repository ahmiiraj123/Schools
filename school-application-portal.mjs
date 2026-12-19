const root=document.getElementById('application-portal');
const cfg=window.SCHOOLS_PILOT??{};
const authKey='dawn:applicant-session';
const analyticsSeen=new Set();
async function signalApplication(kind,event,confirmed=false){
 try{
  const page=kind==='admission'?'admissions':kind==='job'?'jobs':null;
  if(!page||!base||analyticsSeen.has(page+':'+event)||localStorage.getItem('school-website-analytics-choice:dsc')!=='yes')return;
  const {makeWebsiteEvent}=await import('./school-public-site-insights.mjs?v=1');
  if(localStorage.getItem('school-website-analytics-choice:dsc')!=='yes')return;
  const payload=makeWebsiteEvent({slug:'dsc',page,event,consent:true,confirmed});if(!payload)return;
  analyticsSeen.add(page+':'+event);
  await fetch(base+'/rest/v1/rpc/schools_record_public_site_event',{method:'POST',cache:'no-store',credentials:'omit',
   keepalive:true,redirect:'error',headers:{apikey:cfg.key,'content-type':'application/json'},body:JSON.stringify(payload)});
 }catch{}
}
const code=/^[a-f0-9]{64}$/;
const number=/^(?:ADM|JOB)-[A-F0-9]{16}$/;
const withTxt=(tag,txt)=>{const n=document.createElement(tag);if(txt)n.textContent=txt;return n;};
const notes=withTxt('p');notes.setAttribute('role','status');
const getSession=()=>{try{return sessionStorage.getItem(authKey)||'';}catch{return '';}};
const putSession=value=>{try{if(value)sessionStorage.setItem(authKey,value);else sessionStorage.removeItem(authKey);}catch{}};
let session=getSession(), renderEpoch=0;
const button=(label,fn)=>{const n=withTxt('button',label);n.type='button';n.addEventListener('click',fn);return n;};
const show=(heading,description,...other)=>root.replaceChildren(withTxt('h2',heading),withTxt('p',description),...other);
const base=(()=>{try{const u=new URL(cfg.url);return u.protocol==='https:'&&u.origin===cfg.url&&/^[a-z0-9]+\.supabase\.co$/.test(u.hostname)?u.origin:null;}catch{return null;}})();
async function call(payload,edge='schools-application-portal'){
 if(!base||!cfg.key)throw new Error('unavailable');
 const r=await fetch(base+'/functions/v1/'+edge,{method:'POST',cache:'no-store',redirect:'error',credentials:'omit',
  headers:{apikey:cfg.key,'content-type':'application/json'},body:JSON.stringify(payload),signal:AbortSignal.timeout(15000)});
 if(!r.ok)throw new Error(r.status===401?'expired':'unavailable');
 return r.json();
}
function signedOut(){session='';putSession(null);renderEpoch++;lookup();}
const stages={submitted:'Submitted',received:'Received',reviewing:'Under review',interview:'Interview',accepted:'Accepted',declined:'Not accepted',closed:'Closed'};
const report=(x,fromSubmit=false)=>{
 if(fromSubmit&&x.status==='submitted'&&number.test(x.applicationNumber??''))void signalApplication(x.kind,'application_submit',true);
 const label=stages[x.stage];
 if(!number.test(x.applicationNumber??'')||!label)throw new Error('expired');
 const stage=withTxt('p',label);stage.className='application-stage';
 const copy=fromSubmit?(x.emailSent?'A confirmation email was sent to your verified address.':'Your application is saved. If a confirmation email does not arrive, use this number to request a new access link.'):'Only the school can change the application stage.';
 show(x.kind==='job'?'Job application':'Admission application','Application number: '+x.applicationNumber,stage,withTxt('p',copy),
  button('Refresh status',()=>void openSession()),button('Sign out',signedOut));
};
async function openSession(){
 const epoch=++renderEpoch,active=()=>epoch===renderEpoch;
 show('Loading your application','Checking your private access…');
 try{
  const ctx=await call({action:'intake',session});
  if(!active())return;
  void signalApplication(ctx.kind,'portal_visit');
  if(ctx.applicationNumber){report(await call({action:'status',session}));return;}
  const exit=button('Sign out',signedOut),container=withTxt('div');
  root.replaceChildren(container,exit);
  container.addEventListener('input',()=>void signalApplication(ctx.kind,'application_start'),{once:true});
  if(ctx.kind==='admission'){
   const [{mountVerifiedAdmissionWizard},opts]=await Promise.all([import('./school-verified-admissions.mjs'),call({action:'options'},'schools-public-admissions')]);
   if(!active())return;
   mountVerifiedAdmissionWizard(container,{active,branches:opts?.branches??[],verifiedEmail:ctx.email,
    contactType:ctx.contactType,readDraft:()=>call({action:'admission-draft',session,step:0}),
    saveDraft:(step,input)=>call({action:'admission-draft',session,step,input}),
    submit:async input=>{const data=await call({action:'admission-submit',session,input});if(active())queueMicrotask(()=>{if(active())report(data,true);});return data;}});
  }else if(ctx.kind==='job'){
   const [{mountVerifiedJobDetails},opts]=await Promise.all([import('./school-job-verified-details.mjs'),
    call({action:'list',school_slug:'dsc'},'schools-careers')]);
   if(!active())return;
   mountVerifiedJobDetails(container,{vacancies:opts?.vacancies??[],vacancyId:ctx.target,current:active,
    submit:input=>call({action:'job-submit',session,input}),completed:data=>{if(active())report(data,true);}});
  }else throw new Error('expired');
 }catch(err){
  if(!active())return;
  if(err.message==='expired'){session='';putSession(null);lookup('This session has expired or closed. Request a new link if the application is still open.');}
  else show('Application unavailable','We could not load this application. Try again shortly.',button('Try again',()=>void openSession()),button('Sign out',signedOut));
 }
}
function lookup(message=''){
 const siteKey=cfg.applicationPortalSiteKey;
 const form=withTxt('form'),email=withTxt('input'),reference=withTxt('input');
 email.type='email';email.required=true;email.maxLength=254;email.autocomplete='email';
 reference.type='text';reference.required=true;reference.maxLength=20;reference.autocomplete='off';
 const label=(t,child)=>{const l=withTxt('label',t);l.append(child);return l;};
 const challenge=withTxt('div'),submit=withTxt('button','Email me a login link');submit.disabled=true;
 form.append(label('Verified email',email),label('Application number',reference),challenge,submit,notes);
 notes.textContent=message;
 show('Request a login link','Enter your application number and the email used to apply.',form);
 if(typeof siteKey!=='string'||!siteKey){notes.textContent='Online access is not available here yet. Contact the school office.';return;}
 let captcha='',widget;const script=withTxt('script');
 const ready=()=>{if(!window.turnstile||!form.isConnected)return;
  widget=window.turnstile.render(challenge,{sitekey:siteKey,action:'application_portal',callback:t=>{captcha=t;submit.disabled=false;},
   'expired-callback':()=>{captcha='';submit.disabled=true;},'error-callback':()=>{captcha='';submit.disabled=true;notes.textContent='Could not verify this request.';}});};
 if(window.turnstile)ready();
 else{script.src='https://challenges.cloudflare.com/turnstile/v0/api.js?render=explicit';script.addEventListener('load',ready);script.addEventListener('error',()=>{notes.textContent='Could not load verification. Try again shortly.';});document.head.append(script);}
 form.addEventListener('submit',async e=>{
  e.preventDefault();const app=reference.value.trim().toUpperCase();if(!number.test(app)||!captcha){notes.textContent='Enter a valid application number and complete the verification.';return;}
  submit.disabled=true;notes.textContent='Requesting your link…';
  try{await call({action:'request-link',kind:app.startsWith('JOB-')?'job':'admission',email:email.value,applicationNumber:app,challenge:captcha});notes.textContent='If the email and application number match, a fresh login link will arrive.';}
  catch{notes.textContent='Could not request a login link. Try again shortly.';}
  finally{captcha='';if(widget!==undefined)window.turnstile?.reset(widget);}
 });
}
if(root){
 const match=/^#access=([a-f0-9]{64})$/.exec(location.hash);
 if(location.hash)history.replaceState(null,'',location.pathname);
 if(match&&code.test(match[1])){
  const next=button('Open my application',async()=>{
   next.disabled=true;notes.textContent='Checking the link…';
   try{const r=await call({action:'exchange',token:match[1]});if(!code.test(r?.session??''))throw new Error('expired');
    session=r.session;putSession(session);await openSession();}
   catch(err){if(err.message==='expired')lookup('This link has expired or was already used. Request a fresh link.');else{notes.textContent='Could not check this link. Try again shortly.';next.disabled=false;}}
  });
  show('Open your private application','Continue with the secure link sent to your verified email. You do not need to re-enter your details.',next,notes);
 }else if(code.test(session))void openSession();else lookup();
}
