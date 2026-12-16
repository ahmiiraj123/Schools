import assert from 'node:assert/strict';
import test from 'node:test';
import {mountBlockedStudentRequests,mountStudentLoginReview} from '../school-student-login-requests.mjs';
class Element{
 constructor(tag){this.tag=tag;this.children=[];this.listeners={};}
 append(e){this.children.push(e);}
 replaceChildren(){this.children=[];}
 setAttribute(k,v){this[k]=v;}
 addEventListener(k,f){this.listeners[k]=f;}
 fire(k){return this.listeners[k]?.();}
}
globalThis.document={createElement:t=>new Element(t)};
const all=e=>[e,...e.children.flatMap(all)];
const get=(e,text)=>all(e).find(x=>x.textContent===text);
test('blocked student submits only to their school and sees the pending state without dashboard access',async()=>{
 const root=new Element('section'), row={school_id:'school',school_name:'School',status:'blocked'};
 mountBlockedStudentRequests(root,{rows:[row],current:()=>true,errorText:()=> 'Failed',checkAccess:async()=>false,
  submit:async school=>{assert.equal(school,row.school_id);return [{...row,status:'pending'}];}});
 assert.ok(get(root,'No student dashboard access'));
 await get(root,'Request access').fire('click');
 assert.ok(get(root,'Request sent. Waiting for the school to approve it.'));
 assert.equal(get(root,'Request access'),undefined);
});
test('school review uses the exact selected request and explicit confirmation',async()=>{
 const root=new Element('div');let requests=[{request_id:'request',student_name:'Fictional pupil'}];
 const calls=[];
 await mountStudentLoginReview(root,{current:()=>true,errorText:()=> 'Failed',call:async args=>{
  calls.push(args);
  if(!args.p_request_id)return requests;
  requests=[];return {request_id:'request',status:'approved'};
 }});
 assert.ok(get(root,'Fictional pupil'));
 await get(root,'Confirm activation').fire('click');
 assert.deepEqual(calls[1],{p_request_id:'request',p_decision:'approve'});
 assert.ok(get(root,'Student access approved and activated.'));
});
