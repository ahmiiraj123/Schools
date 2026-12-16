import test from 'node:test';
import assert from 'node:assert/strict';
import {leavePayload,mountStudentLeave} from '../school-student-leave.mjs';
const id='31000000-0000-0000-0000-000000000001';
class El{
 constructor(tag){this.tag=tag;this.children=[];this.listeners={};this.ownerDocument=doc;this.value='';this.disabled=false;}
 append(...items){this.children.push(...items);}
 replaceChildren(...items){this.children=items;}
 setAttribute(){}
 addEventListener(k,f){this.listeners[k]=f;}
 event(name){return this.listeners[name]?.({preventDefault(){}});}
}
const doc={createElement(tag){return new El(tag)}};
const all=root=>[root,...root.children.flatMap(all)];
const find=(root,label)=>all(root).find(n=>n.textContent===label);
const settle=()=>new Promise(resolve=>setImmediate(resolve));
test('the school-local date sets permissible leave and a time is mandatory today only',()=>{
 assert.ok(leavePayload('2099-01-01','2099-01-02','14:15').error);
 assert.ok(leavePayload('2099-01-02','2099-01-02','').error);
 assert.deepEqual(leavePayload('2099-01-02','2099-01-02','14:15',' Appointment '),{p_day:'2099-01-02',p_from_time:'14:15',p_reason:'Appointment'});
 assert.deepEqual(leavePayload('2099-01-03','2099-01-02','14:15'),{p_day:'2099-01-03',p_from_time:null,p_reason:null});
});
test('student can submit only from active screen, cannot review requests or see student identities in cards',async()=>{
 const root=new El('div'),calls=[];let current=true;
 await mountStudentLeave(root,{requestAllowed:true,reviewAllowed:false,current:()=>current,rpc:async(name,args)=>{
  calls.push([name,args]);return name==='schools_student_leave_workspace'?{today:'2099-01-02',time_zone:'Europe/London',can_request:true,can_review:true,requests:[{id,student_name:'Internal identity',status:'pending',leave_day:'2099-01-03',reason:'Appointment'}]}:{};
 }});
 const date=find(root,'Leave date').children[0],time=find(root,'Leave starts at (school time)').children[0];
 assert.equal(date.value,'2099-01-02');assert.equal(time.required,true);
 assert.ok(find(root,'Times on this page use the school time zone: Europe/London.'));
 assert.equal(find(root,'Approve leave'),undefined);assert.equal(find(root,'Internal identity'),undefined);
 const form=all(root).find(x=>x.tag==='form');
 form.event('submit');await settle();assert.equal(calls.length,1);
 date.value='2099-01-03';date.event('change');
 assert.equal(time.disabled,true);assert.equal(time.required,false);
 form.event('submit');await settle();
 assert.deepEqual(calls[1],['schools_request_student_leave',{p_day:'2099-01-03',p_from_time:null,p_reason:null}]);
 current=false;form.event('submit');await settle();assert.equal(calls.length,3);
});
test('admin review uses only rendered pending request IDs and exact decisions',async()=>{
 const root=new El('div'),calls=[];
 await mountStudentLeave(root,{branchId:id,requestAllowed:false,reviewAllowed:true,rpc:async(name,args)=>{
  calls.push([name,args]);
  return name==='schools_student_leave_workspace'?{today:'2099-01-02',time_zone:'Europe/London',can_request:true,can_review:true,requests:[
   {id,student_name:'Fictional student',status:'pending',leave_day:'2099-01-02',from_time:'11:15:00'}
  ]}:{};
 }});
 assert.deepEqual(calls[0],['schools_student_leave_workspace',{p_branch_id:id}]);
 assert.equal(find(root,'Send leave request'),undefined);
 assert.ok(find(root,'2099-01-02 · From 11:15'));
 find(root,'Approve leave').event('click');await settle();
 assert.deepEqual(calls[1],['schools_review_student_leave',{p_request_id:id,p_decision:'approved'}]);
});

