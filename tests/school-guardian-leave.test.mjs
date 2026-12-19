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
const descendants=n=>[n,...n.children.flatMap(descendants)];
test('multi-child selection is explicit and history selection remains independent',async()=>{
 const root=new Fake('main'),calls=[],mounted=[];
 await mountGuardianLeave(root,{call:async(method,arg)=>{
  calls.push([method,arg]);
  if(method.endsWith('children'))return [first,second];
  if(method==='schools_guardian_leave_workspace')return {today:'2026-12-19',time_zone:'UTC',requests:[],can_review:true};
  return {requests:arg.p_student_ids.map((student_id,i)=>({student_id,id:i?requestId:first.id,status:'pending'}))};
 },mountForm:async(_,opt)=>mounted.push(opt)});
 const nodes=descendants(root),boxes=nodes.filter(n=>n.type==='checkbox'),select=nodes.find(n=>n.tag==='select');
 assert.equal(mounted[0].reviewAllowed,false);
 await assert.rejects(mounted[0].rpc('schools_request_student_leave_range'),/Select between/);
 await assert.rejects(mounted[0].rpc('schools_review_student_leave',{p_request_id:requestId}));
 boxes[1].checked=true;boxes[0].checked=true;boxes[0].listeners.change();
 select.value=second.id;select.listeners.change();await wait();
 assert.equal((await mounted[1].rpc('schools_student_leave_workspace')).can_review,false);
 await mounted[1].rpc('schools_request_student_leave_range',{p_student_id:requestId,p_day:'2026-12-20',p_ends_on:'2026-12-22'});
 assert.deepEqual(calls,[
  ['schools_guardian_attendance_children',{}],
  ['schools_guardian_leave_workspace',{p_student_id:second.id}],
  ['schools_request_guardian_leave_batch',{p_student_ids:[first.id,second.id],p_day:'2026-12-20',p_ends_on:'2026-12-22',p_from_time:null,p_reason:null}]
 ]);
 assert.ok(nodes.some(n=>n.textContent==='2 separate pending requests were sent.'));
});
test('single child name shows and is selected by default; revoked access clears it',async()=>{
 const root=new Fake('main'),views=[];let fail=false;
 await mountGuardianLeave(root,{call:async(method,args)=>{
  if(method.endsWith('children'))return [first];
  if(fail)throw Object.assign(Error('private failure text'),{code:'42501'});
  assert.deepEqual(args.p_student_ids,[first.id]);
  return {requests:[{student_id:first.id,id:requestId,status:'approved'}]};
 },mountForm:async(_,opt)=>views.push(opt)});
 assert.equal(views.length,1);assert.equal(root.children[0].hidden,false);
 assert.ok(descendants(root).some(n=>n.tag==='strong'&&n.textContent===first.display_name));
 await assert.rejects(views[0].rpc('schools_request_student_leave_range'),/could not be confirmed/);
 fail=true;await assert.rejects(views[0].rpc('schools_student_leave_workspace'),{code:'42501'});
 assert.equal(views[0].current(),false);
 assert.equal(root.children[2].children[0].textContent,'Refresh linked children');
 assert.doesNotMatch(root.children[1].textContent,/private failure text|First Child/);
});
