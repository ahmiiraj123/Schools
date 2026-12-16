import test from 'node:test';
import assert from 'node:assert/strict';
import {mountSubjectProfile,nextSubjectIds} from '../school-subject-profiles.mjs';
const id=n=>'95e50000-0000-4000-8000-'+String(n).padStart(12,'0');
const subject={id:id(1),name:'Maths'},other=id(2),classId=id(3),branch=id(4),teacher=id(5);
class El{
 constructor(doc,tag){this.ownerDocument=doc;this.tag=tag;this.open=true;this.children=[];this.events={};this.value='';this.textContent='';}
 append(...nodes){this.children.push(...nodes);}
 replaceChildren(){this.children=[];}
 addEventListener(name,c){this.events[name]=c;}
 setAttribute(){}
 querySelector(name){return name==='[data-subject-profile-body]'?this.body:this.closeButton;}
 close(){this.open=false;this.events.close?.();}
 async invoke(name){return this.events[name]?.({preventDefault(){}});}
}
const doc={createElement(tag){return new El(doc,tag)}};
const nodes=n=>[n,...n.children.flatMap(nodes)];
const control=(root,label)=>nodes(root).find(n=>n.tag==='button'&&n.textContent===label);
const flush=()=>new Promise(resolve=>setImmediate(resolve));
function createDialog(){const dialog=new El(doc,'dialog');dialog.body=new El(doc,'section');dialog.closeButton=new El(doc,'button');return dialog;}
test('expected class subjects are preserved and stale link state is rejected',()=>{
 assert.deepEqual(nextSubjectIds([other],subject.id,false,true),[other,subject.id]);
 assert.deepEqual(nextSubjectIds([other,subject.id],subject.id,true,false),[other]);
 assert.throws(()=>nextSubjectIds([other,subject.id],subject.id,false,true),e=>e.code==='subject_profile_conflict');
});
test('scoped Subject profile links the class, assigns one teacher, then requires removing that teacher before unlinking',async()=>{
 const dialog=createDialog(),calls=[];
 let linked=false,assigned=false;
 const read=async(table,fields,opts)=>{
  if(table==='school_classes')return [{id:classId,branch_id:branch,name:'Class 8 A',academic_year:'2026–27',room_number:'102'}];
  if(table==='school_branches')return [{id:branch,name:'North'}];
  if(table==='school_class_subjects'){
   if(opts.filters.class_id)return [{subject_id:other},...(linked?[{subject_id:subject.id}]:[])];
   return linked?[{class_id:classId}]:[];
  }
  if(table==='school_teacher_subjects')return assigned?[{class_id:classId,teacher_user_id:teacher}]:[];
 };
 const rpc=async(name,args)=>{
  calls.push([name,args]);
  if(name==='schools_timetable_teachers')return [{user_id:teacher,display_name:'Teacher A',email:'teacher@example.test',membership_active:true}];
  if(name==='schools_set_class_subjects')linked=args.p_subject_ids.includes(subject.id);
  if(name==='schools_set_class_teacher_subject')assigned=args.p_active;
  return true;
 };
 await mountSubjectProfile(dialog,{subject,read,rpc,current:()=>true,manageable:true,errorText:String,branchName:'North'});
 assert.equal(control(dialog.body,'Link class'),undefined);
 assert.ok(!nodes(dialog.body).some(n=>n.textContent==='Class 8 A'));
 await control(dialog.body,'Edit').invoke('click');
 assert.ok(control(dialog.body,'Link class'));
 await control(dialog.body,'Link class').invoke('click');await flush();
 assert.ok(nodes(dialog.body).some(n=>n.tag==='h3'&&n.textContent==='Class 8 A'));
 await control(dialog.body,'Done').invoke('click');
 assert.equal(control(dialog.body,'Assign teacher'),undefined);
 await control(dialog.body,'Edit').invoke('click');
 assert.deepEqual(calls.find(([name])=>name==='schools_set_class_subjects')[1],{p_class_id:classId,p_expected:[other],p_subject_ids:[other,subject.id]});
 const assign=nodes(dialog.body).find(n=>n.tag==='form'&&control(n,'Assign teacher'));
 nodes(assign).find(n=>n.tag==='select').value=teacher;
 await assign.invoke('submit');await flush();
 assert.equal(control(dialog.body,'Assign teacher'),undefined);
 assert.equal(control(dialog.body,'Unlink class'),undefined);
 assert.ok(nodes(dialog.body).some(n=>n.textContent==='Teacher A · teacher@example.test'));
 await control(dialog.body,'Remove teacher link').invoke('click');await flush();
 const unlink=nodes(dialog.body).find(n=>n.tag==='form'&&control(n,'Unlink class'));
 await unlink.invoke('submit');assert.equal(linked,true);
 nodes(unlink).find(n=>n.type==='checkbox').checked=true;
 await unlink.invoke('submit');await flush();
 await control(dialog.body,'Done').invoke('click');
 assert.ok(!nodes(dialog.body).some(n=>n.textContent==='Class 8 A'));
 assert.equal(linked,false);assert.deepEqual(calls.filter(([name])=>name==='schools_set_class_subjects').at(-1)[1].p_subject_ids,[other]);
 assert.ok(calls.every(([name])=>['schools_timetable_teachers','schools_set_class_subjects','schools_set_class_teacher_subject'].includes(name)));
});
test('read-only subject profile never asks for teacher identities and does not show writes',async()=>{
 const dialog=createDialog(),reads=[];
 await mountSubjectProfile(dialog,{subject,manageable:false,current:()=>true,errorText:String,rpc:async()=>{throw Error('Unexpected RPC')},
  read:async(table)=>{reads.push(table);return table==='school_classes'?[{id:classId,name:'Class 8 A',branch_id:branch}]:[];}});
 assert.equal(reads.includes('school_teacher_subjects'),false);
 assert.equal(control(dialog.body,'Link class'),undefined);
 assert.equal(control(dialog.body,'Assign teacher'),undefined);
});


test('branch profile only shows linked classes for the chosen branch, including during edit',async()=>{
 const dialog=createDialog(),differentClass=id(6),differentBranch=id(7);
 await mountSubjectProfile(dialog,{subject,branchId:branch,manageable:true,current:()=>true,errorText:String,
  read:async(table,fields,opts)=>{
    if(table==='school_classes'){
      assert.equal(opts.filters.branch_id,branch);
      return [{id:classId,branch_id:branch,name:'Class 8 A'},{id:differentClass,branch_id:differentBranch,name:'Other branch'}];
    }
    if(table==='school_class_subjects')return [{class_id:classId},{class_id:differentClass}];
    return [];
  },rpc:async()=>[]});
 assert.ok(nodes(dialog.body).some(n=>n.textContent==='Class 8 A'));
 assert.ok(!nodes(dialog.body).some(n=>String(n.textContent).includes('Other branch')));
 await control(dialog.body,'Edit').invoke('click');
 assert.ok(!nodes(dialog.body).some(n=>String(n.textContent).includes('Other branch')));
});
