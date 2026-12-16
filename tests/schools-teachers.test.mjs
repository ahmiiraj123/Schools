import assert from 'node:assert/strict';
import {mountSchoolTeachers,filterTeachers,teacherAvatar,teacherInitials} from '../school-teachers.mjs';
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
 if(!q.p_subject_ids)return {linked:false,selected:[],subjects:[{id:'s1',name:'Mathematics'},{id:'s2',name:'Science',assigned_elsewhere:true,assigned_teacher:'Imran'}]};
 return {linked:q.p_subject_ids.length>0,selected:q.p_subject_ids};
}});
const click=(text)=>by(root,e=>e.tag==='button'&&(e.textContent===text||e.children.some(x=>x.tag==='strong'&&x.textContent===text))).fire('click');
assert.equal(teacherInitials(' Ayesha Khan '),'AK');
assert.equal(teacherAvatar('/teacher-photo.jpg','https://schools.example'),'https://schools.example/teacher-photo.jpg');
assert.equal(teacherAvatar('https://unknown.example/teacher.jpg','https://schools.example'),null);
assert.equal(teacherAvatar('javascript:alert(1)','https://schools.example'),null);
click('Ayesha');await tick();click('Grade 8 A');await tick();
assert.ok(byText(root,'Mathematics'));assert.ok(byText(root,'Assigned to Imran'));
const boxes=getAll(root).filter(e=>e.type==='checkbox');
assert.equal(boxes[1].disabled,true);
const form=by(root,e=>e.tag==='form'),fieldset=by(root,e=>e.tag==='fieldset');
boxes[0].checked=true;fieldset.fire('change');
await form.fire('submit');assert.equal(calls.at(-1).p_subject_ids,undefined);
boxes[2].checked=true;boxes[2].fire('change');await form.fire('submit');
assert.deepEqual(calls.at(-1),{p_teacher_id:'t1',p_class_id:'c1',p_subject_ids:['s1'],p_expected_subjects:[],p_expected_linked:false});
assert.ok(byText(root,'Class and subjects saved.'));
boxes[0].checked=false;fieldset.fire('change');boxes[2].checked=true;boxes[2].fire('change');await form.fire('submit');
assert.deepEqual(calls.at(-1),{p_teacher_id:'t1',p_class_id:'c1',p_subject_ids:[],p_expected_subjects:['s1'],p_expected_linked:true});
assert.ok(byText(root,'Class unlinked.'));
click('Back to classes');click('Back to teachers');click('Bilal');await tick();click('Grade 8 A');await tick();
assert.equal(byText(root,'Save assignments'),undefined);
assert.ok(by(root,e=>e.type==='checkbox').disabled);
console.log('Teacher profile cards, trusted avatar, navigation, conflict lock, review, unlink and inactive access passed.');
