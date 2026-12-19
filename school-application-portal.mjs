const root=document.getElementById('application-portal');
const cfg=window.SCHOOLS_APPLICATION_PILOT??{};
const authKey='schools:applicant-session:v1';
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
async function call(payload){
 if(!base||!cfg.key)throw new Error('unavailable');
 const r=await fetch(base+'/functions/v1/schools-application-portal',{method:'POST',cache:'no-store',redirect:'error',credentials:'omit',
  headers:{apikey:cfg.key,'content-type':'application/json'},body:JSON.stringify(payload),signal:AbortSignal.timeout(15000)});
 if(!r.ok)throw new Error(r.status===401?'expired':'unavailable');
 return r.json();
}
function signedOut(){session='';putSession(null);renderEpoch++;lookup();}
const stages={submitted:'Submitted',received:'Received',reviewing:'Under review',interview:'Interview',accepted:'Accepted',declined:'Not accepted',closed:'Closed'};
const report=(x,fromSubmit=false)=>{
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
  if(ctx.applicationNumber){const data=await call({action:'status',session});if(active())report(data);return;}
  const exit=button('Sign out',signedOut),container=withTxt('div');
  root.replaceChildren(container,exit);
  if(ctx.kind==='admission'){
   const [{mountVerifiedAdmissionWizard},opts]=await Promise.all([import('./school-verified-admissions.mjs'),call({action:'options',kind:'admission'})]);
   if(!active())return;
   mountVerifiedAdmissionWizard(container,{active,branches:(opts.targets??[]).filter(t=>t.id===ctx.target).map(t=>({id:t.id,name:t.label})),verifiedEmail:ctx.email,
    contactType:ctx.contactType,readDraft:()=>call({action:'admission-draft',session,step:0}),
    saveDraft:(step,input)=>call({action:'admission-draft',session,step,input}),
    submit:async input=>{const data=await call({action:'admission-submit',session,input});if(active())queueMicrotask(()=>{if(active())report(data,true);});return data;}});
  }else if(ctx.kind==='job'){
   const [{mountVerifiedJobDetails},opts]=await Promise.all([import('./school-job-verified-details.mjs'),
    call({action:'options',kind:'job'})]);
   if(!active())return;
   mountVerifiedJobDetails(container,{vacancies:(opts.targets??[]).filter(t=>t.id===ctx.target).map(t=>({id:t.id,title:t.label})),vacancyId:ctx.target,current:active,
    submit:input=>call({action:'job-submit',session,input}),completed:data=>{if(active())report(data,true);}});
  }else throw new Error('expired');
 }catch(err){
  if(!active())return;
  if(err.message==='expired'){session='';putSession(null);lookup('This session has expired or closed. Request a new link if the application is still open.');}
  else show('Application unavailable','We could not load this application. Try again shortly.',button('Try again',()=>void openSession()),button('Sign out',signedOut));
 }
}
const label=(text,child)=>{const node=withTxt('label',text);node.append(child);return node;};
const emailField=()=>{const f=withTxt('input');f.type='email';f.required=true;f.maxLength=254;f.autocomplete='email';return f;};
let removeChallenge=()=>{};
let scriptReady;
function verifyForm(form,challenge,submit){
 removeChallenge();
 submit.disabled=true;
 let captcha='',widget;const reset=()=>{
  captcha='';submit.disabled=true;
  if(widget!==undefined)window.turnstile?.reset(widget);
 };
 removeChallenge=()=>{
  captcha='';submit.disabled=true;
  if(widget!==undefined)window.turnstile?.remove(widget);
 };
 if(!base||typeof cfg.applicationPortalSiteKey!=='string'||!cfg.applicationPortalSiteKey){
  notes.textContent='Online access is not available here yet. Contact the school office.';
  return {value:()=>captcha,reset};
 }
 const ready=()=>{
  if(!window.turnstile||!form.isConnected)return;
  widget=window.turnstile.render(challenge,{sitekey:cfg.applicationPortalSiteKey,action:'application_portal',callback:t=>{captcha=t;submit.disabled=false;},
   'expired-callback':()=>{captcha='';submit.disabled=true;},'error-callback':()=>{captcha='';submit.disabled=true;notes.textContent='Could not verify this request.';}});
 };
 if(window.turnstile)ready();
 else{
  scriptReady??=new Promise((resolve,reject)=>{
   const script=withTxt('script');script.src='https://challenges.cloudflare.com/turnstile/v0/api.js?render=explicit';
   script.addEventListener('load',resolve,{once:true});script.addEventListener('error',reject,{once:true});document.head.append(script);
  });
  void scriptReady.then(ready).catch(()=>{if(form.isConnected)notes.textContent='Could not load verification. Try again shortly.';});
 }
 return {value:()=>captcha,reset};
}
function chooser(){
 const links=withTxt('div');links.className='application-actions';
 links.append(button('Start admission',()=>void begin('admission')),button('Start job application',()=>void begin('job')));
 return links;
}
async function begin(kind){
 const epoch=++renderEpoch,active=()=>epoch===renderEpoch,admission=kind==='admission';
 removeChallenge();
 show(admission?'Start an admission application':'Start a job application','Checking current availability…',button('Back to status',()=>lookup()));
 try{
  const result=await call({action:'options',kind});
  if(!active())return;
  const targets=Array.isArray(result.targets)?result.targets:[];
  if(!targets.length){show('Applications not open','There are no '+(admission?'branches accepting applications':'open jobs')+' right now. Contact the school for more information.',button('Back to status',()=>lookup()));return;}
  const form=withTxt('form'),target=withTxt('select'),contact=withTxt('select'),email=emailField(),challenge=withTxt('div');
  target.required=true;target.append(new Option(admission?'Select a branch':'Select an open vacancy',''));
  for(const t of targets)target.append(new Option(t.label,t.id));
  contact.required=true;
  contact.append(new Option('Select who is applying',''),new Option('Parent or legal guardian for an applicant under 18','guardian'),new Option('Adult applicant aged 18 or over','self'));
  const submit=withTxt('button','Email my verification link');submit.type='submit';
  form.append(label(admission?'Branch':'Vacancy',target));
  if(admission)form.append(label('Who is applying?',contact));
  form.append(label(admission?'Parent, guardian or adult applicant email':'Applicant email',email),challenge,submit,notes);
  notes.textContent='';
  show(admission?'Start an admission application':'Start a job application','Verify the email address first. The link opens the private form; no application is sent at this step.',form,button('Back to status',()=>lookup()));
  const proof=verifyForm(form,challenge,submit);
  form.addEventListener('submit',async e=>{
   e.preventDefault();if(!active()||!form.reportValidity()||!proof.value())return;
   const payload={action:'begin',kind,target:target.value,contactType:admission?contact.value:'self',email:email.value,challenge:proof.value()};
   submit.disabled=true;notes.textContent='Requesting your link…';
   try{await call(payload);if(active())notes.textContent='If the selected option is still available, a verification link will arrive at that address.';}
   catch{if(active())notes.textContent='Could not request a link. Try again shortly.';}
   finally{if(active())proof.reset();}
  });
 }catch{
  if(active())show('Applications unavailable','Could not load current options. Try again shortly.',button('Try again',()=>void begin(kind)),button('Back to status',()=>lookup()));
 }
}
function lookup(message=''){
 const epoch=++renderEpoch,active=()=>epoch===renderEpoch;
 removeChallenge();
 const form=withTxt('form'),email=emailField(),reference=withTxt('input');
 reference.type='text';reference.required=true;reference.maxLength=20;reference.autocomplete='off';
 const challenge=withTxt('div'),submit=withTxt('button','Email me a login link');submit.type='submit';
 form.append(label('Verified email',email),label('Application number',reference),challenge,submit,notes);
 notes.textContent=message;
 show('Request a login link','Enter your application number and the email used to apply.',form,cfg.applicationPortalSiteKey?chooser():withTxt('div'));
 const proof=verifyForm(form,challenge,submit);
 form.addEventListener('submit',async e=>{
  e.preventDefault();const app=reference.value.trim().toUpperCase();if(!number.test(app)||!proof.value()){notes.textContent='Enter a valid application number and complete the verification.';return;}
  submit.disabled=true;notes.textContent='Requesting your link…';
  try{await call({action:'request-link',kind:app.startsWith('JOB-')?'job':'admission',email:email.value,applicationNumber:app,challenge:proof.value()});if(active())notes.textContent='If the email and application number match, a fresh login link will arrive.';}
  catch{if(active())notes.textContent='Could not request a login link. Try again shortly.';}
  finally{if(active())proof.reset();}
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
