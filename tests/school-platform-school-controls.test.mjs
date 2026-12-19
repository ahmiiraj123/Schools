import assert from 'node:assert/strict';
import test from 'node:test';
import {mountPlatformSchoolControls} from '../school-platform-school-controls.mjs';
class El {
 constructor(tag){this.tagName=tag;this.children=[];this.attrs={};this.handlers={};this.ownerDocument={createElement:t=>new El(t)};}
 set textContent(v){this.text=String(v);this.children=[];}
 get textContent(){return (this.text??'')+this.children.map(v=>v.textContent).join(' ');}
 append(...nodes){this.children.push(...nodes);}
 replaceChildren(...nodes){this.text='';this.children=nodes;}
 setAttribute(k,v){this.attrs[k]=v;}
 addEventListener(k,v){this.handlers[k]=v;}
 collect(p){return [...(p(this)?[this]:[]),...this.children.flatMap(n=>n.collect(p))];}
}
const school={id:'00000000-0000-4000-8000-000000000001',name:'Fixture School'};
const payload={school_id:school.id,name:'Fixture School',slug:'fixture-school',status:'active',
 branches:[{name:'Fixture Branch'}],branch_count:1,features:{library:true,transport:false,inventory:false,visitors:false,canteen:true,hostel:false},
 access:{owner_count:1,confirmed_owner_count:1,active_staff_count:4,active_plan:true,plan_required:true,workspace_entitled:true,pending_requests:2},
 email:'never@example.invalid'};
test('renders only allowlisted selected-school facts and calls only existing navigation',async()=>{
 const root=new El('main'),go=[];await mountPlatformSchoolControls(root,{school,read:async()=>payload,go:t=>go.push(t)});
 assert.match(root.textContent,/Fixture Branch/);assert.match(root.textContent,/Active plan/);
 assert.doesNotMatch(root.textContent,/never@example/);
 const button=root.collect(n=>n.tagName==='button'&&n.textContent==='School access')[0];await button.handlers.click();
 assert.deepEqual(go,['School access']);
});
test('does not request scope when none is selected; rejects cross-school data and stale response',async()=>{
 const root=new El('main');
 await mountPlatformSchoolControls(root,{school:null,read:async()=>{throw Error('wrong');}});
 assert.match(root.textContent,/Choose a school/);
 await mountPlatformSchoolControls(root,{school,read:async()=>({...payload,school_id:'00000000-0000-4000-8000-000000000002',name:'Other hidden'})});
 assert.doesNotMatch(root.textContent,/Other hidden/);assert.match(root.textContent,/Could not load/);
 let active=true;await mountPlatformSchoolControls(root,{school,active:()=>active,read:async()=>{active=false;return payload;}});
 assert.doesNotMatch(root.textContent,/Fixture Branch/);
});
