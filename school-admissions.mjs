export const STAGES={enquiry:'Enquiry',applied:'Applied',interview:'Interview',accepted:'Accepted',rejected:'Rejected',enrolled:'Enrolled'};
const transitions={enquiry:['applied','rejected'],applied:['interview','accepted','rejected'],interview:['accepted','rejected'],accepted:['rejected']};
const UUID=/^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$/i;
export const isId=v=>typeof v==='string'&&UUID.test(v);
export function nextStages(stage,manager){return (transitions[stage]??[]).filter(x=>manager||!['accepted','rejected'].includes(x))}
export function studentEmail(details){
 const e=String(details?.applicant_email??'').trim(), g=String(details?.guardian_email??'').trim();
 return /^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(e)&&e.toLowerCase()!==g.toLowerCase()?e:'';
}
const add=(p,t,label)=>{const n=document.createElement(t);if(label!==undefined)n.textContent=String(label);p.append(n);return n};
const button=(p,label,fn,type='quiet')=>{const b=add(p,'button',label);b.type='button';b.className=type;b.addEventListener('click',fn);return b};
const info=(p,label)=>{const e=add(p,'p',label);e.className='muted';e.setAttribute('role','status');return e};
const option=(s,id,label)=>{const o=add(s,'option',label);o.value=id};
const labeled=(p,label,t)=>{const l=add(p,'label',label);return add(l,t)};
const displayStage=stage=>STAGES[stage]??'Unknown';
const textField=(p,label,kind,value,max,required=false)=>{
 const i=labeled(p,label,kind==='textarea'?'textarea':'input');
 if(kind!=='textarea')i.type=kind;
 i.value=value??'';i.maxLength=max;i.required=required;i.autocomplete='off';if(kind==='textarea')i.rows=4;
 return i;
};
const date=v=>{const n=new Date(v);return Number.isFinite(+n)?n.toLocaleDateString():'—'};
const contactFields=[['Applicant phone','tel','applicant_phone',40],['Applicant email','email','applicant_email',254],
 ['Parent or guardian name','text','guardian_name',120],['Parent or guardian phone','tel','guardian_phone',40],
 ['Parent or guardian email','email','guardian_email',254]];
export function mountAdmissions(root,{rpc,readClasses,branches,manager,owner,active,errorText,requestInvite,branchId=null}){
 let offset=0,filter='',viewEpoch=0,listEpoch=0,disposed=false;
 const selectedBranch=isId(branchId)?branchId:null;
 const shownBranches=selectedBranch?branches.filter(b=>b.id===selectedBranch):branches;
 const size=25, can=()=>!disposed&&active()&&root.isConnected;
 root.replaceChildren();root.className='stack';
 const top=add(root,'section');top.className='card';
 const bar=add(top,'div');bar.className='row between';
 add(bar,'h2','Admissions');
 const newButton=button(bar,'New admission',()=>editor(null),'action');
 newButton.disabled=!shownBranches.length;
 const filterField=labeled(bar,'Stage','select');option(filterField,'','All stages');
 for(const [key,label] of Object.entries(STAGES))option(filterField,key,label);
 const notice=info(top,shownBranches.length?'':'This branch is unavailable, or no school branches are configured.');
 const results=add(top,'div');
 const panel=add(root,'section');panel.className='card';panel.hidden=true;
 filterField.addEventListener('change',()=>{filter=filterField.value;offset=0;void list()});
 function close(){viewEpoch++;panel.replaceChildren();panel.hidden=true;}
 async function list(){
  if(!can())return;
  const generation=++listEpoch;results.replaceChildren();info(results,'Loading applications…');
  try{
   const rows=await rpc('schools_admissions_list',{p_limit:size+1,p_offset:offset,p_stage:filter||null,p_branch_id:selectedBranch});
   if(!can()||generation!==listEpoch)return;
   if(!Array.isArray(rows))throw Error();
   results.replaceChildren();
   if(!rows.length)info(results,'No applications in this view.');
   else{
    const grid=add(results,'div');grid.className='lookup-results';
    for(const r of rows.slice(0,size)){
     if(!isId(r.id)||(selectedBranch&&r.branch_id!==selectedBranch))continue;
     const row=add(grid,'article');row.className='row between';
     const a=add(row,'div');add(a,'strong',r.applicant_name??'Unnamed applicant');
     const branch=branches.find(b=>b.id===r.branch_id);
     let text=[branch?.name??'Branch unavailable',displayStage(r.stage),date(r.created_at)].join(' · ');
     if(r.student_number)text+=' · '+r.student_number;
     info(a,text);
     button(row,'Open',()=>{void open(r.id)});
    }
   }
   if(offset||rows.length>size){
    const pager=add(results,'div');pager.className='row';
    if(offset)button(pager,'Previous',()=>{offset=Math.max(0,offset-size);void list()});
    if(rows.length>size)button(pager,'Next',()=>{offset+=size;void list()});
   }
  }catch(e){if(can()&&generation===listEpoch){results.replaceChildren();info(results,'Could not load admissions. '+errorText(e));button(results,'Retry',()=>void list())}}
 }
 async function open(id){
  const run=++viewEpoch;panel.replaceChildren();panel.hidden=false;info(panel,'Loading private application…');
  try{
   const row=await rpc('schools_admission_details',{p_admission_id:id});
   if(can()&&run===viewEpoch&&row?.id===id&&(!selectedBranch||row.branch_id===selectedBranch))editor(row);else if(can()&&run===viewEpoch)throw Error();
  }catch(e){if(can()&&run===viewEpoch){panel.replaceChildren();info(panel,'Could not open this application. '+errorText(e));button(panel,'Close',close)}}
 }
 function editor(row,good=''){
  if(!can())return;
  const run=++viewEpoch;panel.replaceChildren();panel.hidden=false;
  const current=()=>can()&&run===viewEpoch;
  const line=add(panel,'div');line.className='row between';
  const heading=add(line,'h2',row?row.applicant_name:'New admission');heading.tabIndex=-1;heading.focus();
  button(line,'Close',close);
  const status=info(panel,good);
  const details=row?.details??{};
  const stage=row?.stage??'enquiry', locked=['enrolled','rejected'].includes(stage)||(stage==='accepted'&&!manager);
  if(locked){
   info(panel,displayStage(stage)+(row?.student_number?' · '+row.student_number:''));
   for(const [label,,key] of contactFields)if(details[key]){add(panel,'strong',label);add(panel,'p',details[key])}
   if(manager)for(const [label,key] of [['Previous school','previous_school'],['Admissions history','history_notes']])if(details[key]){add(panel,'strong',label);add(panel,'p',details[key])}
  }else{
   const form=add(panel,'form');form.className='form-grid';
   const branch=labeled(form,'Branch','select');branch.required=true;
   option(branch,'','Choose a branch');
   for(const b of shownBranches)option(branch,b.id,b.name);
   branch.value=selectedBranch??row?.branch_id??(shownBranches.length===1?shownBranches[0].id:'');
   if(selectedBranch)branch.disabled=true;
   const name=textField(form,'Applicant name','text',row?.applicant_name,100,true);
   const chosen=labeled(form,'Stage','select');
   for(const k of row?[stage,...nextStages(stage,manager)]:['enquiry','applied'])option(chosen,k,displayStage(k));
   chosen.value=stage;
   const fields=contactFields.map(([label,kind,key,max])=>[key,textField(form,label,kind,details[key],max)]);
   if(manager){
    fields.push(['previous_school',textField(form,'Previous school','text',details.previous_school,120)],
      ['history_notes',textField(form,'Admissions history notes (education only)','textarea',details.history_notes,1000)]);
    info(form,'Keep notes to education and admissions. Do not enter medical or safeguarding records or upload identity documents here.');
   }
   const save=add(form,'button',row?'Save changes':'Create admission');save.type='submit';save.className='action';
   form.addEventListener('submit',async e=>{
    e.preventDefault();if(!current()||save.disabled)return;
    save.disabled=true;status.textContent='Saving application…';
    try{
     const saved=await rpc('schools_save_admission_details',{p_branch_id:branch.value,p_applicant_name:name.value.trim(),p_stage:chosen.value,
      p_admission_id:row?.id??null,p_revision:row?.revision??null,p_details:Object.fromEntries(fields.map(([k,n])=>[k,n.value.trim()||null]))});
     if(current()){if(!isId(saved?.id))throw Error();editor(saved,row?'Changes saved.':'Application created.');void list()}
    }catch(e){if(current()){status.textContent='Changes not saved. '+errorText(e);save.disabled=false}}
   });
  }
  if(manager&&stage==='accepted'&&row)mountEnrol(panel,row,current);
  if(stage==='enrolled'&&row)mountInvite(panel,row,current);
 }
 function mountEnrol(parent,row,current){
  const block=add(parent,'section');add(block,'h3','Enrol accepted applicant');
  info(block,'The class must belong to the application branch. The student number is generated automatically.');
  const form=add(block,'form');form.className='form-grid';
  const cls=labeled(form,'Class in the selected branch','select');cls.required=true;option(cls,'','Loading classes…');
  const explicit=studentEmail(row.details);
  let check=null;
  if(explicit){
   const label=add(form,'label');
   check=add(label,'input');check.type='checkbox';
   add(label,'span','Confirm '+explicit+' belongs to the student and may be used for their future login invitation.');
  }else info(form,'No distinct student email is available. You can still enrol. The owner can add the student’s own email before inviting them.');
  const enroll=add(form,'button','Enrol student');enroll.type='submit';enroll.className='action';enroll.disabled=true;
  const state=info(block,'');
  void (async()=>{
   try{
    const classes=await readClasses(row.branch_id);if(!current())return;
    cls.replaceChildren();option(cls,'','Select a class');
    for(const c of classes)if(isId(c.id)&&c.branch_id===row.branch_id)option(cls,c.id,c.name+(c.academic_year?' · '+c.academic_year:''));
    enroll.disabled=cls.children.length<2;
    if(enroll.disabled)state.textContent='No classes found for this branch. Create a class in this branch first.';
   }catch(e){if(current())state.textContent='Unable to load classes. '+errorText(e)}
  })();
  form.addEventListener('submit',async e=>{
   e.preventDefault();if(!current()||enroll.disabled||!isId(cls.value))return;
   enroll.disabled=true;state.textContent='Enrolling student…';
   try{
    const enrolled=await rpc('schools_enrol_admission_record',{p_admission_id:row.id,p_class_id:cls.value,p_revision:row.revision,p_student_email_confirmed:check?.checked===true});
    if(current()){if(!isId(enrolled?.student_id)||!enrolled?.student_number)throw Error();editor(enrolled,'Enrolled. Student number: '+enrolled.student_number+'. No invitation was sent.');void list()}
   }catch(e){if(current()){state.textContent='Not enrolled. '+errorText(e);enroll.disabled=false}}
  });
 }
 function mountInvite(parent,row,current){
  const block=add(parent,'section');
  add(block,'h3','Student login');
  if(!isId(row.student_id)){info(block,'This historical enrolment has no application link. Manage any student login from the Students section.');return}
  if(row.student_has_account){info(block,'The student has a linked account.');return}
  if(!owner){info(block,'The school owner can invite the student after their own email is confirmed.');return}
  if(!row.student_login_email){info(block,'Set the student’s own email in their student profile before sending an invitation. A guardian is not invited from this application.');return}
  if(!requestInvite){info(block,'Email invitations are not available here yet. No login was created or sent.');return}
  info(block,'This sends an invitation to '+row.student_login_email+' so the student can set up or link their own login. It does not create a password for them.');
  const status=info(block,'');
  const send=button(block,'Request student invitation',async()=>{
   if(!current()||send.disabled)return;
   send.disabled=true;status.textContent='Requesting invitation…';
   try{
    const res=await requestInvite({kind:'student',student_id:row.student_id,email:row.student_login_email});
    if(current()){if(res?.status!=='invite_requested')throw Error();status.textContent='Invitation accepted for sending. Email delivery has not been verified.'}
   }catch(e){if(current()){status.textContent='Invitation not confirmed. '+errorText(e);send.disabled=false}}
  });
 }
 void list();return ()=>{disposed=true;listEpoch++;viewEpoch++;root.replaceChildren()};
}
