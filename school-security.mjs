const authenticatorLabels={enabled:'Enabled',not_enabled:'Not set up',unknown:'Status unavailable'};

export function mountSchoolSecurity(root,{
 current,email,authenticator='unknown',canEnroll=false,enroll,signOut
}){
 if(!current())return;
 const doc=root.ownerDocument;
 const el=(tag,value='',cls='')=>{
  const n=doc.createElement(tag);n.textContent=value;if(cls)n.className=cls;return n;
 };
 const pane=el('div','','student-overview-vision');
 const stylesheet=el('link');stylesheet.rel='stylesheet';stylesheet.href='./school-student-overview-style.css?v=1';
 const grid=el('div','','student-overview-grid');
 function card(title,kicker,className=''){
  const view=el('section','','card student-overview-card '+className),head=el('header','','student-overview-card-header'),copy=el('div');
  copy.append(el('p',kicker,'student-overview-card-eyebrow'),el('h2',title));head.append(copy);
  const body=el('div','','stack student-overview-card-body');view.append(head,body);grid.append(view);return body;
 }
 function action(body,label,handler,errorMessage){
  if(typeof handler!=='function')return;
  const error=el('p','','note warn');error.setAttribute('role','status');error.hidden=true;
  const item=el('button',label,'quiet student-overview-card-link');item.type='button';
  item.addEventListener('click',async()=>{
   if(!current()||item.disabled)return;
   item.disabled=true;error.hidden=true;error.textContent='';
   try{await handler();}
   catch{if(current()){error.textContent=errorMessage;error.hidden=false;}}
   finally{if(current())item.disabled=false;}
  });
  body.append(item,error);
 }
 const signedIn=card('Sign-in email','Your account');
 const ownEmail=typeof email==='string'&&email.trim()?email.trim():'Email not available';
 signedIn.append(el('strong',ownEmail),el('p','This is the email address for your signed-in Schools account.','muted'));

 const recovery=el('a','Reset password by email','quiet student-overview-card-link');
 recovery.href='./account.html';
 signedIn.append(recovery);

 const mfa=card('Authenticator app','Two-step sign-in','student-overview-card-progress');
 const status=Object.hasOwn(authenticatorLabels,authenticator)?authenticatorLabels[authenticator]:authenticatorLabels.unknown;
 mfa.append(el('strong',status),el('p',authenticator==='enabled'?
  'Your authenticator app adds a code check when you sign in.' :
  'An authenticator app can add a code check when you sign in.','muted'));
 if(canEnroll===true&&authenticator!=='enabled')action(mfa,'Set up authenticator',enroll,'Could not open authenticator setup. Try again.');

 if(typeof signOut==='function'){
  const session=card('Current session','This browser','student-overview-card-schedule');
  session.append(el('p','Sign out here when you’re finished, especially on a shared device.','muted'));
  action(session,'Sign out of this session',signOut,'Could not sign out. Try again.');
 }
 pane.append(grid);root.replaceChildren(stylesheet,pane);
}
