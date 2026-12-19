const uuid=/^[\da-f]{8}(?:-[\da-f]{4}){3}-[\da-f]{12}$/i;
const inputValue=(v,n,min=1)=>typeof v==='string'&&v.trim().length>=min&&v.trim().length<=n&&!/[\u0000-\u001f\u007f]/.test(v)?v.trim():null;
export function verifiedAdmissionStep(step,model,branches=[]){
 if(step===1){
  const name=inputValue(model?.contact_name,100,2);
  if(!name||!['guardian','self'].includes(model?.applicant_type)||model.eligibility_confirmed!==true)return null;
  return {contact_name:name,applicant_type:model.applicant_type,eligibility_confirmed:true};
 }
 if(step===2){
  const name=inputValue(model?.applicant_name,100,2),grade=inputValue(model?.intended_grade,80);
  const branch=model?.branch_id;
  return name&&grade&&uuid.test(branch??'')&&branches.some(b=>b.id===branch)?{applicant_name:name,intended_grade:grade,branch_id:branch}:null;
 }
 return null;
}
function create(parent,tag,copy,style){
 const n=parent.ownerDocument.createElement(tag);if(copy!==undefined)n.textContent=copy;if(style)n.className=style;parent.append(n);return n;
}
function prepare(root){
 const doc=root.ownerDocument;
 if(!doc.querySelector('link[data-verified-admissions-css]')){
  const link=doc.createElement('link');link.rel='stylesheet';link.href='/school-verified-admissions.css?v=1';link.dataset.verifiedAdmissionsCss='';doc.head.append(link);
 }
}
const flowNames=['Contact details','Application details','Review and submit'];
export async function mountVerifiedAdmissionWizard(root,{active=()=>true,branches=[],verifiedEmail,saveDraft,readDraft,submit}){
 if(!active()||typeof verifiedEmail!=='string'||!verifiedEmail.trim())return false;
 prepare(root);root.replaceChildren();const pane=create(root,'section',undefined,'verified-admission-shell');
 const hero=create(pane,'header',undefined,'verified-admission-hero');create(hero,'p','School admissions','verified-admission-eyebrow');
 create(hero,'h1','Apply for a school place');
 create(hero,'p','Verified email: '+verifiedEmail);create(hero,'p','The school reviews each application. Sending this form does not confirm a place.');
 const status=create(pane,'p','Loading your saved application…');status.setAttribute('role','status');
 const body=create(pane,'section',undefined,'verified-admission-body');
 const allowedBranches=Array.isArray(branches)?branches.filter(b=>uuid.test(b?.id??'')&&typeof b.name==='string'):[];
 let model={},step=1,busy=false;
 function completion(result){
  body.replaceChildren();create(body,'h2','Application submitted');
  const ref=result?.application_number||result?.applicationNumber||result?.reference;
  if(typeof ref==='string'&&ref)create(body,'p','Application reference: '+ref);
  create(body,'p','The school will contact you at your verified email address. No student account or place has been created by this submission.');
  status.textContent='';
 }
 function render(){
  if(!active())return;
  body.replaceChildren();const steps=create(body,'ol',undefined,'verified-admission-steps');
  for(const [i,name] of flowNames.entries()){
   const item=create(steps,'li',String(i+1)+'. '+name);if(i+1===step)item.setAttribute('aria-current','step');
  }
  const heading=create(body,'h2',flowNames[step-1]);heading.tabIndex=-1;heading.focus?.();
  const form=create(body,'form',undefined,'verified-admission-form');
  const control=(label,type,key,placeholder='')=>{
   const wrap=create(form,'label',label), input=create(wrap,'input');input.type=type;input.name=key;input.placeholder=placeholder;
   input.value=model[key]??'';input.required=true;return input;
  };
  const select=(label,key,options)=>{
   const wrap=create(form,'label',label), field=create(wrap,'select');field.name=key;field.required=true;
   for(const [value,copy] of options)create(field,'option',copy).value=value;
   field.value=model[key]??'';return field;
  };
  const tick=(label,key)=>{
   const wrap=create(form,'label',undefined,'verified-admission-check'),input=create(wrap,'input');input.type='checkbox';input.name=key;
   input.checked=model[key]===true;input.required=true;create(wrap,'span',label);return input;
  };
  let collect,confirmed;
  if(step===1){
   const name=control('Contact name','text','contact_name');name.autocomplete='name';name.maxLength=100;
   const type=select('Who is applying?','applicant_type',[['','Choose one'],['guardian','Parent or legal guardian'],['self','Adult applicant']]);
   const eligible=tick('I am the applicant and aged 18 or over, or I am authorised to apply as the parent or legal guardian.','eligibility_confirmed');
   collect=()=>({contact_name:name.value,applicant_type:type.value,eligibility_confirmed:eligible.checked});
  }else if(step===2){
   const name=control('Student full name','text','applicant_name');name.maxLength=100;
   const branch=select('Preferred branch','branch_id',[['','Choose a branch'],...allowedBranches.map(b=>[b.id,b.name])]);
   const grade=control('Year or grade requested','text','intended_grade','For example, Grade 5');grade.maxLength=80;
   collect=()=>({applicant_name:name.value,intended_grade:grade.value,branch_id:branch.value});
   if(!allowedBranches.length)create(form,'p','No branches are accepting applications here. Contact the school.');
   create(form,'p','Do not enter medical details, identification numbers or documents.','verified-admission-hint');
  }else{
   const list=create(form,'dl',undefined,'verified-admission-summary');
   for(const [label,value] of [['Contact name',model.contact_name],['Verified email',verifiedEmail],['Student name',model.applicant_name],['Branch',allowedBranches.find(b=>b.id===model.branch_id)?.name],['Year or grade',model.intended_grade]]){
    const line=create(list,'div');create(line,'dt',label);create(line,'dd',value||'—');
   }
   confirmed=tick('I confirm the information is correct and may be used by the school to review this application.','confirmed');
  }
  const actions=create(form,'div',undefined,'verified-admission-actions');
  const back=step>1?create(actions,'button','Back','quiet'):null;
  if(back){back.type='button';back.addEventListener('click',()=>{if(!busy&&active()){if(collect)model={...model,...collect()};step--;status.textContent='';render();}});}
  const primary=create(actions,'button',step===3?'Submit application':'Save and continue','action');primary.type='submit';
  if(step===2&&!allowedBranches.length)primary.disabled=true;
  form.addEventListener('submit',async e=>{
   e.preventDefault();if(!active()||busy)return;
   const values=step<3?verifiedAdmissionStep(step,collect(),allowedBranches):null;
   if(step<3&&!values||step===3&&!confirmed.checked){status.textContent='Check the required fields before continuing.';return;}
   busy=true;primary.disabled=true;if(back)back.disabled=true;
   status.textContent=step===3?'Submitting your application…':'Saving this step…';
   try{
    if(step===3){const result=await submit({confirmed:true});if(!active())return;
     if(result?.status!=='submitted')throw Error();completion(result);return;
    }
    const saved=await saveDraft(step,values);if(!active())return;
    if(!saved?.draft||typeof saved.draft!=='object')throw Error();
    model={...model,...saved.draft};step++;status.textContent='';render();
   }catch{if(active())status.textContent='Could not save. Check your connection and try again.';}
   finally{busy=false;primary.disabled=false;if(back)back.disabled=false;}
  });
 }
 try{
  const initial=readDraft?await readDraft():null;
  if(!active())return false;
  if(initial?.completed){completion(initial);return true;}
  model=initial?.draft??{};step=verifiedAdmissionStep(1,model,allowedBranches)?verifiedAdmissionStep(2,model,allowedBranches)?3:2:1;
  status.textContent='';render();
  return true;
 }catch{
  if(active())status.textContent='Could not load your saved application. Reopen your verified link and try again.';
  return false;
 }
}
export async function mountVerifiedAdmissionsReview(root,{current=()=>true,call}){
 if(!current())return;
 prepare(root);const panel=create(root,'section',undefined,'verified-admission-shell verified-admission-review');
 create(panel,'h2','Verified online applications');
 create(panel,'p','Only submitted applications appear here. Moving one into Admissions does not approve it, enrol the student, or create a login.');
 const status=create(panel,'p','Loading applications…');status.setAttribute('role','status');
 const list=create(panel,'div',undefined,'verified-admission-list');let offset=0,busy=false;
 async function draw(){
  if(!current())return;
  try{
   const rows=await call({p_action:'list',p_offset:offset});
   if(!current())return;
   if(!Array.isArray(rows))throw Error();
   list.replaceChildren();status.textContent=rows.length?'':'No submitted verified applications.';
   for(const row of rows.slice(0,50)){
    const article=create(list,'article',undefined,'verified-admission-card');
    create(article,'h3',row.applicant_name);
    create(article,'p',[row.intended_grade,row.branch_name].filter(Boolean).join(' · '));
    create(article,'p','Verified contact: '+row.contact_name+' · '+row.contact_email);
    create(article,'p','Reference: '+row.reference);
    if(row.admission_id){create(article,'strong','Added to Admissions');continue;}
    if(!uuid.test(row.intake_id??''))continue;
    const add=create(article,'button','Move to Admissions','quiet');add.type='button';
    add.addEventListener('click',async()=>{
     if(!current()||busy)return;
     busy=add.disabled=true;
     try{
      const saved=await call({p_action:'promote',p_intake_id:row.intake_id});
      if(!current())return;
      if(saved?.status!=='applied')throw Error();
      await draw();
     }catch{if(current())status.textContent='Could not move this application. Please try again.';}
     finally{busy=add.disabled=false;}
    });
   }
   const paging=create(list,'div',undefined,'verified-admission-actions');
   for(const [label,change,show] of [['Previous',-50,offset>0],['Next',50,rows.length>50]]){
    if(!show)continue;const button=create(paging,'button',label,'quiet');button.type='button';button.addEventListener('click',()=>{if(!busy){offset+=change;void draw();}});
   }
  }catch{if(current())status.textContent='Could not load verified applications.';}
 }
 await draw();
}
