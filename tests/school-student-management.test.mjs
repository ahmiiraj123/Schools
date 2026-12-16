import test from 'node:test';
import assert from 'node:assert/strict';
import {mountStudentManagement} from '../school-student-management.mjs';

class Item {
 constructor(tag,doc){this.tag=tag;this.ownerDocument=doc;this.events={};this.nodes=[];this.value='';}
 append(...items){items.forEach(x=>{x.parent=this;this.nodes.push(x)});}
 insertBefore(item,previous){item.parent=this;this.nodes.splice(this.nodes.indexOf(previous),0,item);}
 remove(){this.parent.nodes=this.parent.nodes.filter(x=>x!==this);}
 setAttribute(){}
 addEventListener(key,fn){this.events[key]=fn;}
 focus(){}
 showModal(){this.open=true;}
 close(){this.open=false;this.events.close?.();}
}
const doc={createElement:tag=>new Item(tag,doc)};
const recursively=n=>[n,...n.nodes.flatMap(recursively)];
const named=(r,t)=>recursively(r).find(n=>n.textContent===t);
const pause=()=>new Promise(resolve=>setImmediate(resolve));
const student={id:'student',display_name:'Fictional pupil',class_id:'source'};
const event={preventDefault(){}};
function setup({blocked=false,active=()=>true}={}){
 const root=doc.createElement('main'),hits=[],out=[];
 mountStudentManagement(root,{profile:student,current:active,errorText:()=> 'Unable to manage student.',
  onDeleted:()=>out.push('deleted'),onMoved:label=>out.push(label),
  call:async(key,args)=>{hits.push([key,args]);
   if(args.p_action==='context')return {student_id:student.id,class_id:'source',classes:[{id:'source',name:'Old'},{id:'destination',name:'Grade 6'}]};
   if(args.p_action==='delete'){if(blocked)throw Object.assign(new Error(),{code:'23503'});return {student_id:student.id,deleted:true};}
   return {student_id:student.id,class_id:'destination'};
  }});
 return {root,hits,out};
}
test('manual move submits the selected class and expected current class, not current class as a choice',async()=>{
 const {root,hits,out}=setup(); named(root,'Move class').events.click();await pause();
 assert.equal(hits[0][1].p_action,'context');assert.equal(hits.length,1);
 const select=recursively(root).find(x=>x.tag==='select');
 assert.deepEqual(select.nodes.map(x=>x.value),['','destination']);
 select.value='destination';select.events.change();
 await recursively(root).find(x=>x.tag==='form').events.submit(event);
 assert.deepEqual(hits[1],['schools_manage_student_record',{p_student_id:'student',p_action:'move',p_expected_class_id:'source',p_class_id:'destination'}]);
 assert.deepEqual(out,['Grade 6']);
});
test('deletion uses explicit confirmation; linked students are not reported as deleted',async()=>{
 const {root,hits,out}=setup({blocked:true});
 named(root,'Delete student').events.click();await pause();
 assert.equal(hits.length,1);
 named(root,'Cancel').events.click();assert.equal(hits.length,1);
 named(root,'Delete student').events.click();await pause();
 await recursively(root).find(x=>x.tag==='form').events.submit(event);
 assert.equal(hits.at(-1)[1].p_action,'delete');assert.deepEqual(out,[]);
 assert.ok(named(root,'This student has linked records or history and cannot be deleted.'));
});
test('confirmation returns to list only on verified delete, and a stale screen cannot submit',async()=>{
 let active=true;
 const {root,hits,out}=setup({active:()=>active});
 named(root,'Delete student').events.click();await pause();
 const submit=recursively(root).find(x=>x.tag==='form').events.submit;
 active=false;await submit(event);assert.equal(hits.length,1);
 active=true;await submit(event);assert.equal(hits.length,2);assert.deepEqual(out,['deleted']);
});
