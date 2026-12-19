import test from 'node:test';
import assert from 'node:assert/strict';
import {mountGuardianExams} from '../school-guardian-exams.mjs';
class Node {
 constructor(tag,doc){this.tag=tag;this.ownerDocument=doc;this.nodes=[];this.handlers=new Map();this.textContent='';this.innerHTML='';}
 append(...nodes){this.nodes.push(...nodes);}
 replaceChildren(...nodes){this.nodes=nodes;this.textContent='';this.innerHTML='';}
 setAttribute(k,v){this[k]=v;}
 addEventListener(event,handler){this.handlers.set(event,handler);}
 click(){return this.handlers.get('click')?.();}
 change(){return this.handlers.get('change')?.();}
 querySelector(){return null;}
 get all(){return [this,...this.nodes.flatMap(n=>n.all)];}
 get copy(){return this.all.map(n=>n.textContent+' '+n.innerHTML).join(' ');}
}
const doc={createElement:tag=>new Node(tag,doc)};
doc.head=doc.createElement('head');
const root=()=>doc.createElement('main');
const button=(page,label)=>page.all.find(n=>n.tag==='button'&&n.textContent===label);
const ids=['00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000002'];
const children=ids.map((id,i)=>({id,display_name:'Linked pupil '+(i+1)}));
const row={id:'school exam',name:'Midterm',class_name:'Grade 6',time_zone:'UTC',papers:[{subject:'Maths',scheduled_at:'2026-12-18T10:00:00Z',published:true}]};
const tick=()=>new Promise(resolve=>setTimeout(resolve,0));
test('single verified child default opens ongoing and Parent tabs mirror Student',async()=>{
 const page=root(),calls=[];
 await mountGuardianExams(page,{current:()=>true,listChildren:async()=>[children[0]],read:(...args)=>{
  calls.push(args);return Promise.resolve([row]);
 }});
 assert.deepEqual(calls,[[ids[0],'ongoing',26,0]]);
 assert.equal(page.all.some(x=>x.tag==='select'),false);
 assert.ok(button(page,'Ongoing'));
 assert.ok(button(page,'Upcoming'));
 await button(page,'Past').click();
 assert.match(page.copy,/Recent/);
 assert.match(page.copy,/Midterm/);
});
test('latest uses published-only Student report layout without issue/download and history skips latest',async()=>{
 const page=root(),calls=[];
 const result={...row,sort_at:'2026-12-18T10:00:00Z',papers:[{subject:'Maths',score:68,remark:'Pass'}]};
 await mountGuardianExams(page,{current:()=>true,listChildren:async()=>[children[0]],read:(...args)=>{
  calls.push(args);return Promise.resolve(args[1]==='results'?[result]:[]);
 }});
 await button(page,'Results').click();
 assert.match(page.copy,/Average of graded subjects/);
 assert.match(page.copy,/68%/);
 assert.doesNotMatch(page.copy,/Download|Shareable|QR|Publish results/);
 await button(page,'Past results').click();
 assert.deepEqual(calls.slice(1),[[ids[0],'results',1,0],[ids[0],'results',26,1]]);
 assert.match(page.copy,/68%/);
});
test('multiple children only allow verified ids and ignore a stale response from the previous child',async()=>{
 const page=root(),calls=[];
 let finishA;
 const mounting=mountGuardianExams(page,{current:()=>true,listChildren:async()=>children,read:(id)=>{
  calls.push(id);
  return id===ids[0]?new Promise(resolve=>{finishA=resolve;}):Promise.resolve([{...row,name:'Other selected pupil exam'}]);
 }});
 await tick();
 const choose=page.all.find(n=>n.tag==='select');
 choose.value='invented';await choose.change();assert.deepEqual(calls,[ids[0]]);
 choose.value=ids[1];await choose.change();
 finishA([{...row,name:'Old child secret'}]);await mounting;
 assert.match(page.copy,/Other selected pupil exam/);
 assert.doesNotMatch(page.copy,/Old child secret/);
});
test('unlinked and revoked access are distinct and denied clears roster and grades',async()=>{
 const page=root();
 await mountGuardianExams(page,{current:()=>true,listChildren:async()=>[],read:()=>{throw Error('unexpected');}});
 assert.match(page.copy,/No verified linked children/);
 await mountGuardianExams(page,{current:()=>true,listChildren:async()=>children,read:async()=>{throw {code:'42501'};}});
 assert.match(page.copy,/Linked child access changed/);
 assert.equal(page.all.some(n=>n.tag==='select'),false);
 assert.doesNotMatch(page.copy,/Linked pupil/);
});
