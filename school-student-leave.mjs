const idPattern=/^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$/i;
const asDate=v=>/^\d{4}-\d{2}-\d{2}$/.test(String(v??''));
const asTime=v=>/^(?:[01]\d|2[0-3]):[0-5]\d$/.test(String(v??''));
export function leavePayload(day,today,time,reason=''){
 if(!asDate(day)||!asDate(today)||day<today)return {error:'Choose today or a future date.'};
 if(day===today&&!asTime(time))return {error:'Enter the time your leave starts today.'};
 const clean=String(reason??'').trim();
 if(clean.length>280)return {error:'Keep the optional reason under 280 characters.'};
 return {p_day:day,p_from_time:day===today?time:null,p_reason:clean||null};
}
export async function mountStudentLeave(root,{branchId=null,requestAllowed,reviewAllowed,rpc,current=()=>true,errorText=()=>'Try again.'}){
 const doc=root.ownerDocument??document;
 const el=(tag,label,cls)=>{const n=doc.createElement(tag);if(label!==undefined)n.textContent=String(label);if(cls)n.className=cls;return n;};
 const status=(label,alert=false)=>{const n=el('p',label,alert?'note warn':'muted');n.setAttribute('role',alert?'alert':'status');return n;};
 const button=(label,fn,submit=false)=>{const n=el('button',label,submit?'action':'quiet');n.type=submit?'submit':'button';if(fn)n.addEventListener('click',fn);return n;};
 const field=(label,tag,type)=>{const wrap=el('label',label), n=el(tag);if(type)n.type=type;wrap.append(n);return [wrap,n];};
 let generation=0,busy=false;
 async function load(message=''){
  const run=++generation, active=()=>run===generation&&current();
  root.replaceChildren(status('Loading student leave…'));
  try{
   const data=await rpc('schools_student_leave_workspace',{p_branch_id:branchId});
   if(!active())return;
   if(!Array.isArray(data?.requests)||!asDate(data?.today))throw Error('Invalid leave workspace');
   const canRequest=requestAllowed===true&&data.can_request===true,canReview=reviewAllowed===true&&data.can_review===true;
   if(!canRequest&&!canReview){root.replaceChildren(status('You do not have access to student leave in this workspace.',true));return;}
   const content=el('div',undefined,'stack');
   content.append(status('Times on this page use the school time zone: '+(data.time_zone||'UTC')+'.'));
   if(message)content.append(status(message));
   content.append(button('Refresh leave requests',()=>{if(!busy&&active())void load();}));
   async function save(call,success,feedback,buttons){
    if(!active()||busy)return;
    busy=true;for(const button of buttons)button.disabled=true;feedback.textContent='Saving…';
    try{await call();if(active())await load(success);}
    catch(e){if(active())feedback.textContent='Not saved. '+errorText(e);}
    finally{busy=false;if(active())for(const button of buttons)button.disabled=false;}
   }
   if(canRequest){
    const form=el('form',undefined,'card form-grid'),[dateWrap,day]=field('Leave date','input','date'),[timeWrap,time]=field('Leave starts at (school time)','input','time'),[whyWrap,why]=field('Reason (optional)','textarea');
    day.value=data.today;day.min=data.today;day.required=true;time.required=true;time.step='60';why.maxLength=280;why.rows=2;
    const hint=status('Today: enter when you need to leave. Future dates are for the whole school day.');
    const feedback=status('');
    const request=button('Send leave request',null,true);
    function syncDate(){
     const today=day.value===data.today;
     timeWrap.hidden=!today;time.required=today;time.disabled=!today;
     if(!today)time.value='';
    }
    day.addEventListener('change',syncDate);day.addEventListener('input',syncDate);syncDate();
    form.append(el('h2','Request student leave','span'),hint,dateWrap,timeWrap,whyWrap,status('Use a short reason. Do not include medical records, safeguarding information or documents.'),request,feedback);
    form.addEventListener('submit',e=>{
     e.preventDefault();if(!active()||!canRequest||busy)return;
     const payload=leavePayload(day.value,data.today,time.value,why.value);
     if(payload.error){feedback.textContent=payload.error;return;}
     void save(()=>rpc('schools_request_student_leave',payload),'Leave request sent. Attendance changes only once it is approved.',feedback,[request]);
    });
    content.append(form);
   }
   const queue=el('section',undefined,'card stack');
   queue.append(el('h2',canReview?'Student leave requests':'My leave requests'));
   const allowed=data.requests.filter(row=>idPattern.test(row.id??'')&&asDate(row.leave_day)&&['pending','approved','rejected'].includes(row.status));
   if(!allowed.length)queue.append(status('No leave requests to show.'));
   for(const row of allowed){
    const card=el('article',undefined,'card stack student-leave-request');
    if(canReview)card.append(el('h3',row.student_name||'Student'));
    card.append(el('strong',row.leave_day+' · '+(row.from_time?'From '+String(row.from_time).slice(0,5):'Whole day')),
     status(row.status==='pending'?'Pending approval':row.status==='approved'?'Approved':'Rejected'));
    if(row.reason)card.append(el('p',row.reason));
    if(canReview&&row.status==='pending'){
     const actions=el('div',undefined,'row'),feedback=status('');
     const decide=decision=>save(()=>rpc('schools_review_student_leave',{p_request_id:row.id,p_decision:decision}),decision==='approved'?'Leave approved. The applicable attendance is now marked as approved leave.':'Leave request rejected. Attendance was not changed.',feedback,[approve,reject]);
     const approve=button('Approve leave',()=>void decide('approved')),reject=button('Reject leave',()=>void decide('rejected'));
     actions.append(approve,reject);card.append(actions,feedback);
    }
    queue.append(card);
   }
   content.append(queue);root.replaceChildren(content);
  }catch(e){if(active())root.replaceChildren(status('Could not load student leave. '+errorText(e),true),button('Retry',()=>void load()));}
 }
 await load();
}

