import test from 'node:test';
import assert from 'node:assert/strict';
import {mountParentOverview} from '../school-parent-overview.mjs';

class Node {
 constructor(tag,doc){this.tag=tag;this.ownerDocument=doc;this.nodes=[];this.handlers=new Map();this.textContent='';this.innerHTML='';}
 append(...nodes){this.nodes.push(...nodes);}
 replaceChildren(...nodes){this.nodes=nodes;this.textContent='';this.innerHTML='';}
 setAttribute(key,value){this[key]=value;}
 addEventListener(event,handler){this.handlers.set(event,handler);}
 dispatch(event){return this.handlers.get(event)?.();}
 get all(){return [this,...this.nodes.flatMap(n=>n.all)];}
 get copy(){return this.all.map(n=>n.textContent+' '+n.innerHTML).join(' ');}
}
const doc={createElement:tag=>new Node(tag,doc)};
const root=()=>doc.createElement('main');
const one={student_id:'example-a',display_name:'Linked A',status:'present'};
const two={student_id:'example-b',display_name:'Linked B',status:'unmarked'};
const result=(title,marks=5,status='pass')=>({title,marks,max_marks:10,status});
const btn=(page,label)=>page.all.find(node=>node.tag==='button'&&node.textContent===label);
const tick=()=>new Promise(resolve=>setTimeout(resolve,0));
const context=opts=>({current:()=>true,loadRoster:async()=>({roster:[one]}),loadResults:async()=>[],go:()=>{},...opts});

test('one linked child opens directly with Student-style cards and all four shortcuts',async()=>{
 const page=root(), requested=[], navigation=[];
 await mountParentOverview(page,context({loadResults:async id=>{requested.push(id);return [result('Reading'),result('Draft',9,'not_recorded')];},go:route=>navigation.push(route)}));
 assert.ok(page.all.some(n=>n.className==='student-overview-hero'));
 assert.equal(page.all.some(n=>n.tag==='select'),false);
 assert.match(page.copy,/Linked A/);
 assert.match(page.copy,/Present/);
 assert.match(page.copy,/Reading/);
 assert.doesNotMatch(page.copy,/Draft/);
 assert.deepEqual(requested,['example-a']);
 for(const label of ['Open classes','Open timetable','Open attendance','Open fees'])btn(page,label).dispatch('click');
 assert.deepEqual(navigation,['Classes','Timetable','Attendance','Fees & finance']);
});

test('switching a linked child ignores late results from the previous child and rejects invented selections',async()=>{
 const page=root(), requested=[];
 let resolve;
 const wait=mountParentOverview(page,context({loadRoster:async()=>({roster:[one,two]}),loadResults:id=>{
  requested.push(id);
  return id===one.student_id?new Promise(done=>{resolve=done;}):Promise.resolve([result('Second child marks')]);
 }}));
 await tick();
 const picker=page.all.find(n=>n.tag==='select');
 picker.value='unlinked';picker.dispatch('change');
 assert.deepEqual(requested,['example-a']);
 picker.value=two.student_id;picker.dispatch('change');
 await tick();
 resolve([result('Previous child marks')]);await wait;
 assert.deepEqual(requested,['example-a','example-b']);
 assert.match(page.copy,/Second child marks/);
 assert.doesNotMatch(page.copy,/Previous child marks/);
 assert.match(page.copy,/Unmarked/);
});

test('no link shows a real empty state and never fetches a result',async()=>{
 const page=root(), requested=[];
 await mountParentOverview(page,context({loadRoster:async()=>({roster:[]}),loadResults:async id=>requested.push(id)}));
 assert.match(page.copy,/No verified linked children/);
 assert.equal(page.all.some(n=>n.className==='student-overview-grid'),false);
 assert.deepEqual(requested,[]);
});

test('roster failure is distinct from no links and can be retried',async()=>{
 const page=root();
 let tries=0;
 await mountParentOverview(page,context({loadRoster:async()=>{if(!tries++)throw Error('private detail');return {roster:[one]};}}));
 assert.match(page.copy,/Could not load linked children/);
 assert.doesNotMatch(page.copy,/private detail|No verified linked children/);
 btn(page,'Retry overview').dispatch('click');await tick();
 assert.match(page.copy,/Linked A/);
});

test('results failure preserves attendance and can be retried',async()=>{
 const page=root();
 let tries=0;
 await mountParentOverview(page,context({loadResults:async()=>{if(!tries++)throw Error('private detail');return [result('Recovered marks')];}}));
 assert.match(page.copy,/Present/);
 assert.match(page.copy,/Could not load published marks/);
 btn(page,'Retry marks').dispatch('click');await tick();
 assert.match(page.copy,/Recovered marks/);
 assert.doesNotMatch(page.copy,/private detail/);
});

test('navigation away prevents an outstanding request from painting results',async()=>{
 const page=root(), requested=[];
 let current=true;
 let resolve;
 const wait=mountParentOverview(page,context({current:()=>current,loadRoster:()=>new Promise(done=>{resolve=done;}),loadResults:async id=>requested.push(id)}));
 current=false;resolve({roster:[one]});await wait;
 assert.deepEqual(requested,[]);
 assert.doesNotMatch(page.copy,/Linked A/);
});

test('server access denial clears already painted child data',async()=>{
 const page=root();
 await mountParentOverview(page,context({loadRoster:async()=>({roster:[one,two]}),loadResults:async()=>{throw {code:'42501'};}}));
 assert.match(page.copy,/Linked child access changed/);
 assert.doesNotMatch(page.copy,/Linked A|Linked B|Present/);
 assert.equal(page.all.some(n=>n.tag==='select'),false);
});
