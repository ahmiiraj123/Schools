const uuid=/^[\da-f]{8}(?:-[\da-f]{4}){3}-[\da-f]{12}$/i;
const inputValue=(v,n,min=1)=>typeof v==='string'&&v.trim().length>=min&&v.trim().length<=n&&!/[\u0000-\u001f\u007f]/.test(v)?v.trim():null;
const phoneValue=v=>typeof v==='string'&&v.trim().length<=40&&(!v.trim()||/^(?=.*[0-9])[+0-9(). -]+$/.test(v.trim()))?v.trim():null;
const optionalText=(v,n,multiline=false)=>{
 if(v==null)return '';
 if(typeof v!=='string'||v.trim().length>n||/[<>]/.test(v))return null;
 return (multiline?v.replace(/[\r\n]/g,''):v).match(/[\u0000-\u001f\u007f]/)?null:v.trim();
};
export function verifiedAdmissionStep(step,model,branches=[]){
 if(step===1){
  const name=inputValue(model?.contact_name,100,2);
  if(!name||!['guardian','self'].includes(model?.applicant_type)||model.eligibility_confirmed!==true)return null;
  const phone=model.guardian_phone===undefined?'':phoneValue(model.guardian_phone??'');
  if(phone===null||model.applicant_type==='self'&&phone)return null;
  return {contact_name:name,applicant_type:model.applicant_type,eligibility_confirmed:true,
   ...(model.guardian_phone!==undefined?{guardian_phone:phone}:{})};
 }
 if(step===2){
  const name=inputValue(model?.applicant_name,100,2),grade=inputValue(model?.intended_grade,80);
  const branch=model?.branch_id;
  const phone=model.applicant_phone===undefined?'':phoneValue(model.applicant_phone??'');
  return name&&grade&&phone!==null&&uuid.test(branch??'')&&branches.some(b=>b.id===branch)?{applicant_name:name,intended_grade:grade,branch_id:branch,
   ...(model.applicant_phone!==undefined?{applicant_phone:phone}:{})}:null;
 }
 if(step===3){
  const school=optionalText(model?.previous_school,120),grade=optionalText(model?.previous_grade,40),
   result=optionalText(model?.previous_result_summary,400,true);
  return school!==null&&grade!==null&&result!==null?{previous_school:school,previous_grade:grade,previous_result_summary:result}:null;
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
const flowNames=['Contact details','Application details','Previous schooling','Review and submit'];
export async function mountVerifiedAdmissionWizard(root,{active=()=>true,branches=[],verifiedEmail,contactType,saveDraft,readDraft,submit}){
 if(!active()||typeof verifiedEmail!=='string'||!verifiedEmail.trim())return false;
 prepare(root);root.replaceChildren();const pane=create(root,'section',undefined,'verified-admission-shell');
 const hero=create(pane,'header',undefined,'verified-admission-hero');create(hero,'p','School admissions','verified-admission-eyebrow');
 create(hero,'h1','Apply for a school place');
 create(hero,'p','Verified email: '+verifiedEmail);create(hero,'p','The school reviews each application. Sending this form does not confirm a place.');
 const status=create(pane,'p','Loading your saved application…');status.setAttribute('role','status');
 const body=create(pane,'section',undefined,'verified-admission-body');
 const allowedBranches=Array.isArray(branches)?branches.filter(b=>uuid.test(b?.id??'')&&typeof b.name==='string'):[];
 let model={},step=1,busy=false;
 const fixedType=['guardian','self'].includes(contactType)?contactType:null;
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
   if(fixedType){type.value=fixedType;type.disabled=true;}
   const eligible=tick('I am the applicant and aged 18 or over, or I am authorised to apply as the parent or legal guardian.','eligibility_confirmed');
   const guardianPhone=control('Guardian phone (optional)','tel','guardian_phone');guardianPhone.required=false;guardianPhone.maxLength=40;guardianPhone.autocomplete='tel';
   const showGuardian=()=>{const disabled=type.value!=='guardian';guardianPhone.disabled=disabled;guardianPhone.parentElement.hidden=disabled;};
   type.addEventListener('change',showGuardian);showGuardian();
   collect=()=>({contact_name:name.value,applicant_type:type.value,eligibility_confirmed:eligible.checked,guardian_phone:type.value==='guardian'?guardianPhone.value:''});
  }else if(step===2){
   const name=control('Student full name','text','applicant_name');name.maxLength=100;
   const branch=select('Preferred branch','branch_id',[['','Choose a branch'],...allowedBranches.map(b=>[b.id,b.name])]);
   const grade=control('Year or grade requested','text','intended_grade','For example, Grade 5');grade.maxLength=80;
   const phone=control('Applicant phone (optional)','tel','applicant_phone');phone.required=false;phone.maxLength=40;
   collect=()=>({applicant_name:name.value,intended_grade:grade.value,branch_id:branch.value,applicant_phone:phone.value});
   if(!allowedBranches.length)create(form,'p','No branches are accepting applications here. Contact the school.');
   create(form,'p','Do not enter medical details, identification numbers or documents.','verified-admission-hint');
  }else if(step===3){
   create(form,'p','Leave these blank for a first-time pupil. Do not upload records or enter private history notes.');
   const previousSchool=control('Previous school (optional)','text','previous_school');previousSchool.required=false;previousSchool.maxLength=120;
   const previousGrade=control('Previous grade (optional)','text','previous_grade');previousGrade.required=false;previousGrade.maxLength=40;
   const summary=create(create(form,'label','Previous result summary (optional)'),'textarea');
   summary.rows=3;summary.name='previous_result_summary';summary.maxLength=400;summary.value=model.previous_result_summary??'';
   collect=()=>({previous_school:previousSchool.value,previous_grade:previousGrade.value,previous_result_summary:summary.value});
  }else{
   const list=create(form,'dl',undefined,'verified-admission-summary');
   for(const [label,value] of [['Contact name',model.contact_name],['Verified email',verifiedEmail],['Student name',model.applicant_name],['Branch',allowedBranches.find(b=>b.id===model.branch_id)?.name],['Year or grade',model.intended_grade],['Applicant phone',model.applicant_phone],['Guardian phone',model.guardian_phone],['Previous school',model.previous_school],['Previous grade',model.previous_grade],['Previous result summary',model.previous_result_summary]]){
    const line=create(list,'div');create(line,'dt',label);create(line,'dd',value||'—');
   }
   confirmed=tick('I confirm the information is correct and may be used by the school to review this application.','confirmed');
  }
  const actions=create(form,'div',undefined,'verified-admission-actions');
  const back=step>1?create(actions,'button','Back','quiet'):null;
  if(back){back.type='button';back.addEventListener('click',()=>{if(!busy&&active()){if(collect)model={...model,...collect()};step--;status.textContent='';render();}});}
  const primary=create(actions,'button',step===4?'Submit application':'Save and continue','action');primary.type='submit';
  if(step===2&&!allowedBranches.length)primary.disabled=true;
  form.addEventListener('submit',async e=>{
   e.preventDefault();if(!active()||busy)return;
   const values=step<4?verifiedAdmissionStep(step,collect(),allowedBranches):null;
   if(step<4&&!values||step===4&&!confirmed.checked){status.textContent='Check the required fields before continuing.';return;}
   busy=true;primary.disabled=true;if(back)back.disabled=true;
   status.textContent=step===4?'Submitting your application…':'Saving this step…';
   try{
    if(step===4){const result=await submit({confirmed:true});if(!active())return;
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
  model=initial?.draft??{};step=verifiedAdmissionStep(1,model,allowedBranches)?verifiedAdmissionStep(2,model,allowedBranches)?model.education_complete===true?4:3:2:1;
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
    for(const [caption,key] of [['Applicant phone','applicant_phone'],['Guardian phone','guardian_phone'],['Previous school','previous_school'],['Previous grade','previous_grade'],['Previous result summary','previous_result_summary']]){
     if(row[key])create(article,'p',caption+': '+row[key]);
    }
    const add=create(article,'button','Choose intended class','quiet');add.type='button';
    add.addEventListener('click',async()=>{
     if(!current()||busy)return;
     busy=add.disabled=true;
     try{
      const options=await call({p_action:'classes',p_intake_id:row.intake_id});
      if(!current())return;
      if(!Array.isArray(options))throw Error();
      const valid=options.filter(item=>uuid.test(item.id??'')&&typeof item.name==='string');
      const form=create(article,'form',undefined,'verified-admission-form');
      const select=create(create(form,'label','Intended class in the application branch'),'select');
      select.required=true;
      create(select,'option','Choose a class').value='';
      for(const item of valid)create(select,'option',item.name+(item.academic_year?' · '+item.academic_year:'')).value=item.id;
      const move=create(form,'button','Move to Admissions','action');move.type='submit';move.disabled=!valid.length;
      if(!valid.length)create(form,'p','No classes in this branch. Create a class first.');
      add.hidden=true;
      form.addEventListener('submit',async e=>{
       e.preventDefault();if(!current()||busy||!valid.some(item=>item.id===select.value))return;
       busy=move.disabled=true;
       try{
        const saved=await call({p_action:'promote',p_intake_id:row.intake_id,p_class_id:select.value});
        if(!current())return;
        if(saved?.status!=='applied')throw Error();
        await draw();
       }catch{if(current())status.textContent='Could not move this application. Please try again.';}
       finally{busy=move.disabled=false;}
      });
     }catch{if(current())status.textContent='Could not load class options. Please try again.';}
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
