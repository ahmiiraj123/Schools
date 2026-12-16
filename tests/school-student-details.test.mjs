import test from 'node:test';
import assert from 'node:assert/strict';
import {mountStudentProfile} from '../school-student-profile.mjs';
class Node {
 constructor(tag,doc){this.tag=tag;this.ownerDocument=doc;this.children=[];this.events={};this.textContent='';this.value='';}
 append(...nodes){this.children.push(...nodes);}
 replaceChildren(...nodes){this.children=nodes;}
 setAttribute(){}
 addEventListener(event,fn){this.events[event]=fn;}
}
const doc={createElement(tag){return new Node(tag,doc);}};
const all=n=>[n,...n.children.flatMap(all)];
const tick=()=>new Promise(resolve=>setImmediate(resolve));
const student='37000000-0000-0000-0000-000000000001';
async function setup(own){
 const root=doc.createElement('main'),requests=[]; let gender='female';
 await mountStudentProfile(root,{own,studentId:own?null:student,current:()=>true,call:async(method,args)=>{
  requests.push({method,args});
  if(method==='schools_student_profile')return {id:student,revision:'fixture',display_name:'Fixture Student',student_number:'ST-1'};
  if(method==='schools_student_gender')return {gender};
  if(method==='schools_set_student_gender'){gender=args.p_gender;return {gender};}
  if(method==='schools_guardian_access_summary')return {guardians:[],pending:0};
  return {};
 }});
 await tick();return {root,requests};
}
test('staff profile groups student information and edits optional gender separately',async()=>{
 const {root,requests}=await setup(false),nodes=all(root);
 assert.ok(nodes.some(n=>n.className?.includes('student-profile-hero')));
 assert.ok(nodes.some(n=>n.textContent==='Official details'));
 const gender=nodes.find(n=>n.name==='student-gender');
 assert.equal(gender.value,'female');
 gender.value='';const form=nodes.find(n=>n.className==='student-gender-form');
 await form.events.submit({preventDefault(){}});
 assert.deepEqual(requests.find(x=>x.method==='schools_set_student_gender').args,{p_student_id:student,p_gender:null});
 assert.ok(all(root).some(n=>n.textContent==='Gender saved.'));
});
test('student self profile never requests staff-only gender data',async()=>{
 const {root,requests}=await setup(true);
 assert.ok(!all(root).some(n=>n.name==='student-gender'));
 assert.ok(!requests.some(r=>r.method.endsWith('_gender')));
});
