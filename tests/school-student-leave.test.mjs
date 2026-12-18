import test from 'node:test';
import assert from 'node:assert/strict';
import {leavePayload,mountStudentLeave} from '../school-student-leave.mjs';
const id='31000000-0000-0000-0000-000000000001';
class El{
 constructor(tag){this.tag=tag;this.children=[];this.listeners={};this.dataset={};this.ownerDocument=doc;this.value='';this.disabled=false;}
 append(...items){this.children.push(...items);}
 replaceChildren(...items){this.children=items;}
 setAttribute(){}
 addEventListener(k,f){this.listeners[k]=f;}
 event(name){return this.listeners[name]?.({preventDefault(){}});}
}
const doc={
 head:{append(){}},
 createElement(tag){return new El(tag);},
 createElementNS(_namespace,tag){return new El(tag);},
 querySelector(){return null;}
};
const all=root=>[root,...root.children.flatMap(all)];
const find=(root,label)=>all(root).find(n=>n.textContent===label);
const settle=()=>new Promise(resolve=>setImmediate(resolve));
test('the school-local date sets permissible leave and a time is mandatory today only',()=>{
 assert.ok(leavePayload('2099-01-01','2099-01-02','14:15').error);
 assert.ok(leavePayload('2099-01-02','2099-01-02','').error);
 assert.deepEqual(leavePayload('2099-01-02','2099-01-02','14:15',' Appointment '),{p_day:'2099-01-02',p_ends_on:'2099-01-02',p_from_time:'14:15',p_reason:'Appointment'});
 assert.deepEqual(leavePayload('2099-01-03','2099-01-02','14:15'),{p_day:'2099-01-03',p_ends_on:'2099-01-03',p_from_time:null,p_reason:null});
});
test('student can submit only from active screen, cannot review requests or see student identities in cards',async()=>{
 const root=new El('div'),calls=[];let current=true;
 await mountStudentLeave(root,{requestAllowed:true,reviewAllowed:false,current:()=>current,rpc:async(name,args)=>{
  calls.push([name,args]);return name==='schools_student_leave_workspace'?{today:'2099-01-02',time_zone:'Europe/London',can_request:true,can_review:true,requests:[{id,student_name:'Internal identity',status:'pending',leave_day:'2099-01-03',reason:'Appointment'}]}:{};
 }});
 const date=find(root,'From date').children[0],end=find(root,'To date (inclusive)').children[0],time=find(root,'Leave starts at (school time)').children[0];
 assert.equal(date.value,'2099-01-02');assert.equal(end.value,date.value);assert.equal(time.required,true);
 assert.ok(find(root,'Times on this page use the school time zone: Europe/London.'));
 assert.equal(find(root,'Approve leave'),undefined);assert.equal(find(root,'Internal identity'),undefined);
 assert.ok(find(root,'Plan time away from school'));assert.ok(find(root,'3 Jan 2099'));assert.equal(find(root,'Pending approval').dataset.leaveState,'pending');
 const form=all(root).find(x=>x.tag==='form');
 form.event('submit');await settle();assert.equal(calls.length,1);
 date.value='2099-01-03';date.event('change');
 assert.equal(time.disabled,true);assert.equal(time.required,false);assert.equal(end.value,'2099-01-03');
 end.value='2099-01-06';end.event('change');
 form.event('submit');await settle();
 assert.deepEqual(calls[1],['schools_request_student_leave_range',{p_day:'2099-01-03',p_ends_on:'2099-01-06',p_from_time:null,p_reason:null}]);
 current=false;form.event('submit');await settle();assert.equal(calls.length,3);
});
test('admin review uses only rendered pending request IDs and exact decisions',async()=>{
 const root=new El('div'),calls=[];
 await mountStudentLeave(root,{branchId:id,requestAllowed:false,reviewAllowed:true,rpc:async(name,args)=>{
  calls.push([name,args]);
  return name==='schools_student_leave_workspace'?{today:'2099-01-02',time_zone:'Europe/London',can_request:true,can_review:true,requests:[
   {id,student_name:'Fictional student',status:'pending',leave_day:'2099-01-02',ends_on:'2099-01-04',from_time:'11:15:00'},
   {id:'31000000-0000-0000-0000-000000000002',student_name:'Legacy',status:'approved',leave_day:'2099-01-06'}
  ]}:{};
 }});
 assert.deepEqual(calls[0],['schools_student_leave_workspace',{p_branch_id:id}]);
 assert.equal(find(root,'Send leave request'),undefined);
 assert.ok(find(root,'2099-01-02 to 2099-01-04 (inclusive) · First day from 11:15'));
 assert.ok(find(root,'2099-01-06 · Whole day'));
 find(root,'Approve leave').event('click');await settle();
 assert.deepEqual(calls[1],['schools_review_student_leave',{p_request_id:id,p_decision:'approved'}]);
});


test('rejects invalid and reversed dates; today cutoff is retained for a longer leave',()=>{
 assert.ok(leavePayload('2099-02-30','2099-02-01','',null,'2099-03-03').error);
 assert.ok(leavePayload('2099-02-03','2099-02-01','',null,'2099-02-02').error);
 assert.ok(leavePayload('2099-02-01','2099-02-01','',null,'2099-02-03').error);
 assert.deepEqual(leavePayload('2099-02-01','2099-02-01','10:30','', '2099-02-03'),{p_day:'2099-02-01',p_ends_on:'2099-02-03',p_from_time:'10:30',p_reason:null});
});
test('refresh preserves unsent range and cutoff; successful submit clears the form',async()=>{
 const root=new El('div'),calls=[];
 await mountStudentLeave(root,{requestAllowed:true,rpc:async(name,args)=>{
  calls.push([name,args]);return name==='schools_student_leave_workspace'?{today:'2099-01-02',can_request:true,requests:[]}:{};
 }});
 const value=(label,value)=>{const el=find(root,label).children[0];if(value!==undefined){el.value=value;el.event('input');}return el.value;};
 value('To date (inclusive)','2099-01-04');value('Leave starts at (school time)','12:10');value('Reason (optional)','Appointment');
 find(root,'Refresh leave requests').event('click');await settle();
 assert.equal(value('To date (inclusive)'),'2099-01-04');
 assert.equal(value('Leave starts at (school time)'),'12:10');
 assert.equal(value('Reason (optional)'),'Appointment');
 all(root).find(x=>x.tag==='form').event('submit');await settle();
 assert.deepEqual(calls[2],['schools_request_student_leave_range',{p_day:'2099-01-02',p_ends_on:'2099-01-04',p_from_time:'12:10',p_reason:'Appointment'}]);
 assert.equal(value('To date (inclusive)'),'2099-01-02');assert.equal(value('Reason (optional)'),'');
});
