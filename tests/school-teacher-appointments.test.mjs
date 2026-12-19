import test from 'node:test';
import assert from 'node:assert/strict';
import {mountTeacherAppointments} from '../school-teacher-appointments.mjs';

class Node {
 constructor(tag,doc){this.tag=tag;this.ownerDocument=doc;this.nodes=[];this.handlers=new Map();this.textContent='';}
 append(...nodes){this.nodes.push(...nodes);}
 replaceChildren(...nodes){this.nodes=nodes;this.textContent='';}
 setAttribute(k,v){this[k]=v;}
 addEventListener(event,handler){this.handlers.set(event,handler);}
 click(){return this.handlers.get('click')?.();}
 get all(){return [this,...this.nodes.flatMap(n=>n.all)];}
 get copy(){return this.all.map(n=>n.textContent).join(' ');}
}
const doc={createElement:tag=>new Node(tag,doc)};
const root=()=>doc.createElement('main');
const button=(page,label)=>page.all.find(n=>n.tag==='button'&&n.textContent===label);
const tick=()=>new Promise(resolve=>setTimeout(resolve,0));
const base={time_zone:'Europe/London',server_now:'2026-06-12T09:00:00Z',has_more:false};
const row={student_name:'Example Pupil',starts_at:'2026-06-12T09:30:00Z',status:'confirmed'};
test('upcoming loads by default, formats school time and identifies confirmed vs pending',async()=>{
 const page=root(),calls=[];
 await mountTeacherAppointments(page,{current:()=>true,call:async (...args)=>{calls.push(args);return {...base,appointments:[row,{...row,status:'requested',student_name:'Pending Pupil'}]};}});
 assert.deepEqual(calls,[['upcoming',0]]);
 assert.match(page.copy,/My Appointments/);
 assert.match(page.copy,/Example Pupil/);
 assert.match(page.copy,/Confirmed/);
 assert.match(page.copy,/Pending approval/);
 assert.match(page.copy,/10:30/);
 assert.match(page.copy,/School time/);
 assert.equal(button(page,'Upcoming')['aria-pressed'],'true');
 assert.equal(button(page,'Confirm'),undefined);
});
test('history and paging reload from server and ignore stale upcoming response',async()=>{
 const page=root(),calls=[];
 let initial;
 const mounting=mountTeacherAppointments(page,{current:()=>true,call:(tab,offset)=>{
  calls.push([tab,offset]);
  if(tab==='upcoming')return new Promise(resolve=>{initial=resolve;});
  const name=offset?'Older appointment':'Past appointment';
  return Promise.resolve({...base,has_more:!offset,appointments:[{...row,status:'requested',starts_at:'2026-06-11T09:30Z',student_name:name}]});
 }});
 button(page,'Past appointments').click();await tick();
 initial({...base,appointments:[row]});await mounting;
 assert.doesNotMatch(page.copy,/Example Pupil/);
 assert.match(page.copy,/Past appointment/);
 assert.match(page.copy,/Not confirmed/);
 button(page,'Older').click();await tick();
 assert.match(page.copy,/Older appointment/);
 assert.deepEqual(calls,[['upcoming',0],['past',0],['past',25]]);
});
test('empty and failed states stay distinct and a visible retry works',async()=>{
 const page=root();let attempts=0;
 await mountTeacherAppointments(page,{current:()=>true,call:async()=>{if(!attempts++)throw new Error('private details');return {...base,appointments:[]};}});
 assert.match(page.copy,/Could not load appointments/);
 assert.doesNotMatch(page.copy,/private details/);
 button(page,'Try again').click();await tick();
 assert.match(page.copy,/No upcoming appointments/);
});
test('invalid rows stay hidden without showing internal details',async()=>{
 const page=root();
 await mountTeacherAppointments(page,{current:()=>true,call:async()=>({...base,appointments:[{...row,starts_at:'bad time',student_name:'Hidden name'},{...row,status:'draft',student_name:'Internal draft'}]})});
 assert.doesNotMatch(page.copy,/Hidden name|Internal draft/);
});
test('quiet Teacher refresh keeps history offset and focus, then closes on access denial',async()=>{
 const page=root(),calls=[];let options,stopped=false,allowed=true,label='Initial';
 const cleanup=await mountTeacherAppointments(page,{current:()=>allowed,freshnessScope:{schoolId:'school-one',accountId:'teacher-one'},
  freshnessFactory:input=>(options=input,{start(){},seed(){},syncScope(){},stop(){stopped=true;}}),
  call:async (tab,offset)=>{calls.push([tab,offset]);return {...base,has_more:offset===0,appointments:[{...row,student_name:label}]};}});
 button(page,'Past appointments').click();await tick();button(page,'Older').click();await tick();
 const pagingButton=button(page,'Previous page');
 doc.activeElement=pagingButton;pagingButton.closest=()=>pagingButton;
 const body=page.all.find(n=>n.nodes.some(k=>k.tag==='nav'&&k['aria-label']==='Appointment pages'));
 body.contains=el=>el===pagingButton;doc.createElement=tag=>{const n=new Node(tag,doc);Object.defineProperty(n,'children',{get:()=>n.nodes});n.focus=()=>{doc.activeElement=n;};return n;};
 label='Updated History';
 const scoped=options.getScope(),snapshot=await options.read({scope:scoped,signal:new AbortController().signal});
 assert.match(scoped.viewKey,/past:25$/);assert.deepEqual(calls.at(-1),['past',25]);
 assert.equal(options.apply(snapshot),true);assert.match(page.copy,/Updated History/);
 assert.equal(doc.activeElement,button(page,'Previous page'));assert.equal(button(page,'Past appointments')['aria-pressed'],'true');
 assert.equal(options.apply({data:{denied:true}}),true);assert.doesNotMatch(page.copy,/Updated History/);
 allowed=false;assert.equal(options.getScope(),null);assert.equal(options.apply(snapshot),false);
 cleanup();assert.equal(stopped,true);delete doc.activeElement;doc.createElement=tag=>new Node(tag,doc);
});
