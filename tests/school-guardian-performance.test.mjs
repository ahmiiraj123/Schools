import {test} from 'node:test';
import assert from 'node:assert/strict';
import {mountGuardianPerformance} from '../school-guardian-performance.mjs';
class El {
 constructor(tag,doc){this.tagName=tag;this.ownerDocument=doc;this.children=[];this.handlers={};this.textContent='';this.value='';}
 append(...nodes){this.children.push(...nodes);}
 replaceChildren(...nodes){this.children=nodes;}
 setAttribute(){}
 addEventListener(event,fn){this.handlers[event]=fn;}
}
const doc={createElement:tag=>new El(tag,doc)};
const id=n=>'10000000-0000-4000-8000-'+String(n).padStart(12,'0');
const childA={id:id(1),display_name:'Child A'},childB={id:id(2),display_name:'Child B'};
test('single linked child loads both panels and never forwards caller overrides',async()=>{
 const root=doc.createElement('main'),calls=[];
 await mountGuardianPerformance(root,{call:(method,args)=>{
  calls.push([method,args]);return method==='schools_guardian_attendance_children'?[childA]:[];
 },mountResults:(_,{call})=>call('schools_assessment_performance',{p_student_id:id(666),p_branch_id:id(777),p_limit:10,p_offset:0}),
 mountAttendance:(_,{call})=>call('schools_my_attendance_summary',{p_student_id:id(666),p_period:'year',p_anchor:null})});
 assert.equal(root.children[0].hidden,true);
 assert.deepEqual(calls,[
  ['schools_guardian_attendance_children',{}],
  ['schools_guardian_assessment_performance',{p_student_id:childA.id,p_limit:10,p_offset:0}],
  ['schools_guardian_performance_attendance',{p_student_id:childA.id,p_period:'year',p_anchor:null}]
 ]);
});
test('siblings require selection, switching blocks previous requests and revocation clears both widgets',async()=>{
 const root=doc.createElement('main'),mounts=[],calls=[];
 let revoked=false;
 await mountGuardianPerformance(root,{call:(method,args)=>{
  calls.push([method,args]);if(method==='schools_guardian_attendance_children')return [childA,childB];
  if(revoked){const e=new Error('Permission denied');e.code='42501';throw e;}return [];
 },mountResults:(_,opts)=>mounts.push(opts),mountAttendance:()=>{}});
 assert.equal(mounts.length,0);
 const picker=root.children[0].children[0].children.at(-1);
 picker.value=childA.id;await picker.handlers.change();assert.equal(mounts.length,1);
 picker.value=childB.id;await picker.handlers.change();assert.equal(mounts.length,2);
 await assert.rejects(mounts[0].call('schools_assessment_performance',{p_limit:10,p_offset:0}));
 assert.equal(calls.length,1);
 revoked=true;
 await assert.rejects(mounts[1].call('schools_assessment_performance',{p_limit:10,p_offset:0}),{code:'42501'});
 assert.equal(root.children[0].hidden,true);
 assert.equal(root.children[2].children.length,1);
 assert.equal(mounts[1].current(),false);
});
