import assert from 'node:assert/strict';
import {test} from 'node:test';
import {mountGuardianLeave} from '../school-guardian-leave.mjs';
const first={id:'10000000-0000-0000-0000-000000000001',display_name:'First Child'};
const second={id:'10000000-0000-0000-0000-000000000002',display_name:'Second Child'};
const requestId='10000000-0000-0000-0000-000000000003';
class Fake{
 constructor(tag){this.tag=tag;this.children=[];this.listeners={};this.ownerDocument={createElement:t=>new Fake(t)};}
 append(...items){this.children.push(...items);}
 replaceChildren(...items){this.children=items;}
 setAttribute(){}
 addEventListener(name,fn){this.listeners[name]=fn;}
}
const wait=()=>new Promise(r=>setImmediate(r));
test('multiple children require deliberate selection and leave adapter never exposes approving',async()=>{
 const root=new Fake('main'),calls=[],mounted=[];
 await mountGuardianLeave(root,{call:async(method,arg)=>{
  calls.push([method,arg]);
  if(method.endsWith('children'))return [first,second];
  if(method==='schools_guardian_leave_workspace')return {today:'2026-12-19',time_zone:'UTC',requests:[],can_review:true};
  return {id:requestId,status:'pending'};
 },mountForm:async(_,opt)=>mounted.push(opt)});
 const select=root.children[0].children[0].children[0];
 assert.equal(mounted.length,0);assert.equal(select.value,'');
 select.value=second.id;select.listeners.change();await wait();
 assert.equal(mounted[0].reviewAllowed,false);
 assert.equal((await mounted[0].rpc('schools_student_leave_workspace')).can_review,false);
 await assert.rejects(mounted[0].rpc('schools_review_student_leave',{p_request_id:requestId}));
 await mounted[0].rpc('schools_request_student_leave_range',{p_student_id:first.id,p_day:'2026-12-20',p_ends_on:'2026-12-22'});
 assert.deepEqual(calls,[
  ['schools_guardian_attendance_children',{}],
  ['schools_guardian_leave_workspace',{p_student_id:second.id}],
  ['schools_request_guardian_leave_range',{p_student_id:second.id,p_day:'2026-12-20',p_ends_on:'2026-12-22',p_from_time:null,p_reason:null}]
 ]);
});
test('single child auto opens, unconfirmed submissions fail, and a revoked link hides names and clears forms',async()=>{
 const root=new Fake('main'),views=[];let fail=false;
 await mountGuardianLeave(root,{call:async method=>{
  if(method.endsWith('children'))return [first];
  if(fail)throw Object.assign(Error('private failure text'),{code:'42501'});
  return {id:requestId,status:'approved'};
 },mountForm:async(_,opt)=>views.push(opt)});
 assert.equal(views.length,1);assert.equal(root.children[0].hidden,true);
 await assert.rejects(views[0].rpc('schools_request_student_leave_range'),/could not be confirmed/);
 fail=true;await assert.rejects(views[0].rpc('schools_student_leave_workspace'),{code:'42501'});
 assert.equal(views[0].current(),false);
 assert.equal(root.children[2].children[0].textContent,'Refresh linked children');
 assert.doesNotMatch(root.children[1].textContent,/private failure text|First Child/);
});
