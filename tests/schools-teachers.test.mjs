import assert from 'node:assert/strict';
import {mountSchoolTeachers,filterTeachers,teacherAvatar,teacherInitials} from '../school-teachers.mjs';
class Element{
 constructor(tag){this.tag=tag;this.children=[];this.listeners={};this.value='';this.disabled=false;}
 append(e){e.parent=this;this.children.push(e);}
 showModal(){this.open=true;}
 close(){this.open=false;this.fire('close');}
 remove(){if(this.parent)this.parent.children=this.parent.children.filter(x=>x!==this);}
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

assert.equal(byText(root,'Edit access'),undefined);
const directory=new Element('div'),accessCalls=[],payRules=[];
await mountSchoolTeachers(directory,{active:()=>true,call:async q=>q.p_teacher_id?{active:q.p_teacher_id==='t1',classes:[]}:{teachers},
 errorText:()=> 'Unavailable',mountPayRules:async(_pane,id,current)=>payRules.push({id,current}),panelAccess:{
  read:async id=>{accessCalls.push(['read',id]);return {panels:['attendance','classes'],can_mark_attendance:true};},
  save:async (id,panels,mark)=>{accessCalls.push(['save',id,panels,mark]);return {panels,can_mark_attendance:mark};}
 }});
byText(directory,'Ayesha').parent.fire('click');await tick();
assert.equal(byText(directory,'Edit access')['aria-haspopup'],'dialog');
assert.equal(byText(directory,'Pay rules')['aria-haspopup'],'dialog');
byText(directory,'Pay rules').fire('click');await tick();
const payDialog=by(directory,e=>e.tag==='dialog');
assert.ok(payDialog.open);assert.equal(payRules[0]?.id,'t1');assert.equal(payRules[0].current(),true);
byText(payDialog,'Close').fire('click');assert.equal(payRules[0].current(),false);
byText(directory,'Edit access').fire('click');await tick();
const dialog=by(directory,e=>e.tag==='dialog');assert.equal(dialog.open,true);
assert.ok(byText(dialog,'Edit access · Ayesha'));
assert.equal(by(dialog,e=>e.value==='attendance').checked,true);
assert.equal(by(dialog,e=>e.value==='timetable').checked,false);
assert.equal(byText(dialog,'Save access').disabled,true);
const mark=byText(dialog,'Mark and publish attendance').parent.children[0];
mark.checked=false;mark.fire('change');
await by(dialog,e=>e.tag==='form').fire('submit');
assert.deepEqual(accessCalls,[['read','t1'],['save','t1',['classes','attendance'],false]]);
assert.equal(byText(dialog,'Save access').disabled,true);
assert.ok(byText(dialog,'Teacher access saved.'));
byText(dialog,'Close').fire('click');assert.equal(by(directory,e=>e.tag==='dialog'),undefined);
byText(directory,'Back to teachers').fire('click');byText(directory,'Bilal').parent.fire('click');await tick();
assert.equal(byText(directory,'Edit access'),undefined);
assert.equal(byText(directory,'Pay rules'),undefined);
console.log('Teacher access and scoped pay rules popups passed.');
