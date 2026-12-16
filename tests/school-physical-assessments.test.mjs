import assert from 'node:assert/strict';
import test from 'node:test';
import {checkInClassMarks,mountPhysicalAssessments} from '../school-physical-assessments.mjs';

const roster=[{student_id:'a',student_name:'Student <A>',status:'not_recorded',marks:null},{student_id:'b',student_name:'Student B',status:'not_recorded',marks:null}];
test('draft permits missing, but publishing requires recorded marks or explicit Missed',()=>{
 const data=new Map([['m0','0']]);
 assert.deepEqual(checkInClassMarks(data,roster,10,false),{rows:[{student_id:'a',marks:0,missed:false}]});
 assert.equal(checkInClassMarks(data,roster,10,true).index,1);
 data.set('missed1','on');
 assert.deepEqual(checkInClassMarks(data,roster,10,true),{rows:[{student_id:'a',marks:0,missed:false},{student_id:'b',marks:null,missed:true}]});
 data.set('m0','10.001');assert.equal(checkInClassMarks(data,roster,10,false).index,0);
 data.set('m0','1.001');assert.equal(checkInClassMarks(data,roster,10,false).index,0);
 data.set('m0','9.25');assert.equal(checkInClassMarks(data,roster,10,false).rows[0].marks,9.25);
});
const element=()=>{
 let markup='';const events={},nodes=new Map();
 const find=key=>{if(!nodes.has(key))nodes.set(key,element());return nodes.get(key);};
 return {events,nodes,find,value:'',disabled:false,textContent:'',focus(){this.focused=true;},
  set innerHTML(html){markup=html;nodes.clear();},get innerHTML(){return markup;},
  querySelector:find,addEventListener:(name,fn)=>{events[name]=fn;}};
};
const tick=()=>new Promise(resolve=>setImmediate(resolve));
const activate=(root,control)=>root.find('[data-in-class="'+control+'"]').events.click();
const setForm=root=>{
 const form=root.find('[data-in-class="form"]');
 const elements=[];elements.namedItem=name=>form.find(name);
 form.elements=elements;
 return form;
};
// Attach elements objects to every dialog form mock as soon as markup mounts.
const mockRoot=()=>{
 const root=element(),lookup=root.querySelector;
 root.querySelector=key=>{
  const el=lookup(key);
  if(key==='[data-in-class="form"]'&&!el.elements){const arr=[];arr.namedItem=name=>el.find(name);el.elements=arr;}
  return el;
 };
 return root;
};
test('assigned teacher creates draft from linked pair, enters marks and publishes with confirmation',async()=>{
 const root=mockRoot(),calls=[];
 const calendar='2026-12-16',state={published:false,entries:roster};
 const assessment={id:'test-1',class_id:'class-a',subject_id:'subject-a',class_name:'Grade 8A',subject_name:'Math',title:'Week 7 <Maths>',max_marks:10,passing_marks:6,assessed_on:calendar,updated_at:'2026-12-16T12:00:00Z'};
 const rpc=async(name,params)=>{
  calls.push([name,params]);
  if(name==='schools_assignment_choices')return [{class_id:'class-a',class_name:'Grade 8A',subject_id:'subject-a',subject_name:'Math'}];
  if(name==='schools_physical_assessments')return [];
  if(name==='schools_physical_assessment')return {...assessment,...state};
  if(name==='schools_save_physical_assessment'){
   state.published=params.p_publish;
   if(params.p_publish)state.entries=roster.map((s,i)=>({...s,marks:params.p_entries[i].marks,status:i===0?'pass':'missed'}));
   return {id:'test-1',published:state.published};
  }
  throw new Error('Unexpected RPC '+name);
 };
 const prior=globalThis.FormData;
 globalThis.FormData=class{constructor(form){return form.fixtureData;}};
 try{
  await mountPhysicalAssessments(root,{school:'tenant',branch:'branch-a',active:()=>true,rpc,errorText:e=>e.message});
  assert.equal(calls[0][1].p_branch_id,'branch-a');
  activate(root,'new');assert.match(root.innerHTML,/Grade 8A/);
  const creation=setForm(root),cls=creation.find('class_id'),sub=creation.find('subject_id');
  cls.value='class-a';cls.events.change();assert.match(sub.innerHTML,/Math/);
  const submit=()=>creation.events.submit({preventDefault(){}});
  creation.fixtureData=new Map(Object.entries({date:calendar,max_marks:'10',passing_marks:'6',title:assessment.title}));
  sub.value='inaccessible';await submit();
  assert.equal(calls.filter(([name])=>name==='schools_save_physical_assessment').length,0);
  sub.value='subject-a';await submit();
  assert.match(root.innerHTML,/Student &lt;A&gt;/);assert.doesNotMatch(root.innerHTML,/Student <A>/);
  const editor=setForm(root),publish=()=>editor.events.submit({preventDefault(){},submitter:{value:'publish'}});
  editor.fixtureData=new Map([['m0','6'],['missed1','on']]);await publish();
  assert.match(editor.find('[role=status]').textContent,/Confirm/);
  editor.fixtureData.set('confirm','on');await publish();
  assert.deepEqual(calls.filter(([name])=>name==='schools_save_physical_assessment').map(([,p])=>[p.p_publish,p.p_entries]),[
   [false,[]],[true,[{student_id:'a',marks:6,missed:false},{student_id:'b',marks:null,missed:true}]]
  ]);
  assert.equal(calls.filter(([name])=>name==='schools_save_physical_assessment').at(-1)[1].p_expected_updated_at,assessment.updated_at);
  assert.match(root.innerHTML,/6 \/ 10 · Pass/);assert.match(root.innerHTML,/— · Missed/);assert.doesNotMatch(root.innerHTML,/Publish results/);
 }finally{globalThis.FormData=prior;}
});
