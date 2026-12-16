import assert from 'node:assert/strict';
import {mountSchoolTeachers,filterTeachers} from '../school-teachers.mjs';
class Element{
 constructor(tag){this.tag=tag;this.children=[];this.listeners={};this.value='';this.disabled=false;}
 append(e){this.children.push(e);}
 replaceChildren(){this.children=[];}
 setAttribute(k,v){this[k]=v;}
 addEventListener(k,f){this.listeners[k]=f;}
 get options(){return this.children;}
 fire(k){return this.listeners[k]?.({preventDefault(){}});}
}
globalThis.document={createElement:t=>new Element(t)};
const getAll=e=>[e,...e.children.flatMap(getAll)];
const byText=(e,text)=>getAll(e).find(x=>x.textContent===text);
const by=(e,p)=>getAll(e).find(p);
const tick=()=>new Promise(resolve=>setImmediate(resolve));
const teachers=[{id:'t1',name:'Ayesha',active:true},{id:'t2',name:'Bilal',active:false}];
assert.deepEqual(filterTeachers(teachers,' AYESHA ').map(x=>x.id),['t1']);
const root=new Element('div'),calls=[];
await mountSchoolTeachers(root,{active:()=>true,branchName:'Barnala',errorText:()=> 'Unavailable',call:async q=>{
 calls.push(q);
 if(!q.p_teacher_id)return {teachers};
 if(!q.p_class_id)return {active:q.p_teacher_id==='t1',classes:[{id:'c1',name:'Grade 8 A',branch:'Barnala',year:'2026–27',linked:false}]};
 if(!q.p_subject_ids)return {linked:false,selected:[],subjects:[{id:'s1',name:'Mathematics'},{id:'s2',name:'Science'}]};
 return {linked:true,selected:q.p_subject_ids};
}});
byText(root,'Ayesha').fire('click');await tick();
let picker=by(root,e=>e.tag==='select');picker.value='c1';picker.fire('change');await tick();
assert.ok(byText(root,'Mathematics'));assert.ok(byText(root,'Science'));
getAll(root).find(e=>e.tag==='input'&&e.type==='checkbox').checked=true;
await by(root,e=>e.tag==='form').fire('submit');
assert.deepEqual(calls.at(-1),{p_teacher_id:'t1',p_class_id:'c1',p_subject_ids:['s1'],p_expected_subjects:[],p_expected_linked:false});
assert.ok(byText(root,'Class and subjects saved.'));
assert.ok(byText(root,'Save subjects'));
byText(root,'Bilal · Inactive').fire('click');await tick();
picker=by(root,e=>e.tag==='select');picker.value='c1';picker.fire('change');await tick();
assert.equal(byText(root,'Link class'),undefined);
assert.ok(by(root,e=>e.type==='checkbox').disabled);
console.log('Teacher search, class detail, subject save and inactive access passed.');
