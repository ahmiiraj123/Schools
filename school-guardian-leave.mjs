import {guardianAttendanceChildren} from './school-guardian-attendance.mjs?v=1';
import {mountStudentLeave} from './school-student-leave.mjs?v=1';
const validId=id=>typeof id==='string'&&/^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$/i.test(id);
export async function mountGuardianLeave(root,{call,current=()=>true,errorText=()=> 'Try again.',mountForm=mountStudentLeave}){
 if(!current())return;
 const doc=root.ownerDocument;
 const el=(tag,text,cls)=>{const e=doc.createElement(tag);if(text!=null)e.textContent=text;if(cls)e.className=cls;return e;};
 const chooser=el('header',null,'card row'),label=el('label','Child'),picker=el('select'),notice=el('p',null,'muted'),frame=el('section',null,'stack');
 chooser.hidden=true;label.append(picker);chooser.append(label);notice.setAttribute('role','status');frame.setAttribute('aria-label','Linked child leave requests');
 root.replaceChildren(chooser,notice,frame);
 let sequence=0,children=[],busy=false;
 const refresh=()=>{const b=el('button','Refresh linked children','quiet');b.type='button';b.addEventListener('click',()=>void loadChildren());return b;};
 const option=(value,label)=>{const o=el('option',label);o.value=value;return o;};
 async function open(childId){
  const child=children.find(c=>c.id===childId);
  if(!current()||busy||!child)return;
  const run=++sequence,active=()=>current()&&run===sequence;
  picker.value=childId;notice.textContent='Leave requests for '+child.display_name;
  const container=el('div',null,'stack');frame.replaceChildren(container);
  try{
   await mountForm(container,{current:active,errorText,requestAllowed:true,reviewAllowed:false,rpc:async(method,args={})=>{
    if(!active())throw Error('Leave view changed.');
    const request=method==='schools_request_student_leave_range';
    if(method!=='schools_student_leave_workspace'&&!request)throw Error('Only requesting leave is available here.');
    if(request){busy=true;picker.disabled=true;}
    try{
     if(!request){
      const value=await call('schools_guardian_leave_workspace',{p_student_id:childId});
      if(!active())throw Error('Leave view changed.');
      return {...value,can_request:true,can_review:false};
     }
     const submitted=await call('schools_request_guardian_leave_range',{
      p_student_id:childId,p_day:args.p_day,p_ends_on:args.p_ends_on,p_from_time:args.p_from_time??null,p_reason:args.p_reason??null
     });
     if(!active())throw Error('Leave view changed.');
     if(!validId(submitted?.id)||submitted.status!=='pending')throw Error('The leave request could not be confirmed.');
     return submitted;
    }catch(error){
     if(active()&&(error?.code==='42501'||error?.status===403)){
      sequence++;children=[];chooser.hidden=true;picker.replaceChildren();
      notice.textContent='Leave requests for this child are no longer available.';frame.replaceChildren(refresh());
     }
     throw error;
    }finally{if(request){busy=false;picker.disabled=false;}}
   }});
  }catch(e){if(active()){notice.textContent='Could not load leave requests. '+errorText(e);frame.replaceChildren(refresh());}}
 }
 async function loadChildren(){
  if(!current()||busy)return;
  const run=++sequence,active=()=>current()&&sequence===run;
  chooser.hidden=true;notice.textContent='Loading verified child links…';frame.replaceChildren();
  try{
   const rows=await call('schools_guardian_attendance_children',{});
   if(!active())return;
   children=guardianAttendanceChildren(rows);
   if(!children.length){notice.textContent='No verified child accounts are linked to this school.';return;}
   if(children.length===1){await open(children[0].id);return;}
   picker.replaceChildren(option('','Choose a child'),...children.map(child=>option(child.id,child.display_name)));
   picker.value='';chooser.hidden=false;notice.textContent='Choose which child you want to request leave for.';
  }catch(e){if(active()){notice.textContent='Could not load verified links. '+errorText(e);frame.replaceChildren(refresh());}}
 }
 picker.addEventListener('change',()=>{
  if(!current()||busy)return;
  if(!picker.value){sequence++;notice.textContent='Choose which child you want to request leave for.';frame.replaceChildren();return;}
  void open(picker.value);
 });
 await loadChildren();
}
