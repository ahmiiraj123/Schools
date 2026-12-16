import assert from 'node:assert/strict';
import {mountAdmissions,nextStages,studentEmail,resultCardLabel} from '../school-admissions.mjs';
const aid='a021fef1-2f00-454a-a324-00dd00ac2501',school='a021fef1-2f00-454a-a324-00dd00ac2502',chosen='a021fef1-2f00-454a-a324-00dd00ac2503',
 other='a021fef1-2f00-454a-a324-00dd00ac2504',cls='a021fef1-2f00-454a-a324-00dd00ac2505',student='a021fef1-2f00-454a-a324-00dd00ac2506';
class El {
 constructor(tag){this.tag=tag;this.children=[];this.handlers={};this.isConnected=true;this.hidden=false;this.disabled=false;this.value='';this.checked=false;this.open=false;}
 addEventListener(k,f){this.handlers[k]=f}
 append(node){this.children.push(node)}
 replaceChildren(){this.children=[]}
 setAttribute(k,v){this[k]=v}
 focus(){}
 showModal(){this.open=true}
 close(){this.open=false}
 remove(){}
 click(){return this.handlers.click?.({preventDefault(){}})}
 submit(){return this.handlers.submit?.({preventDefault(){}})}
}
globalThis.document={createElement:(t)=>new El(t)};
const all=(n)=>[n,...n.children.flatMap(all)];
const get=(n,text)=>all(n).find(x=>x.textContent===text);
const wait=()=>new Promise(r=>setImmediate(r));
const row={id:aid,intended_class_id:cls,intended_class_name:'Year 7',applicant_name:'<strong>Fixture applicant</strong>',stage:'accepted',branch_id:chosen,created_at:'2026-12-16',revision:'r1',
 details:{applicant_email:'student@example.invalid',guardian_email:'parent@example.invalid',history_notes:'School history'}};
const branches=[{id:chosen,name:'Main'},{id:other,name:'Other branch'}];
assert.deepEqual(nextStages('interview',false),[]);
assert.deepEqual(nextStages('interview',true),['accepted','rejected']);
assert.equal(resultCardLabel('Grade 8 A'),'Grade 7 result card');
assert.equal(resultCardLabel('Class 8'),'Grade 7 result card');
assert.equal(resultCardLabel('Reception'),'Previous grade result card');
assert.equal(studentEmail({applicant_email:'PARENT@example.invalid',guardian_email:'parent@example.invalid'}),'');
let calls=[], sent=[],active=true;
const root=new El('div');
const cleanup=mountAdmissions(root,{rpc:async(name,args)=>{
 calls.push([name,args]);
 if(name==='schools_admissions_list')return [row,{...row,id:student,branch_id:other,applicant_name:'Other branch applicant'}];
 if(name==='schools_admission_details')return row;
 if(name==='schools_enrol_admission_record')return {...row,stage:'enrolled',student_number:'ST-0101010101',student_id:student,student_login_email:'student@example.invalid'};
 },readClasses:async b=>{assert.equal(b,chosen);return [{id:cls,branch_id:chosen,name:'Year 7',academic_year:'2026/27'},{id:student,branch_id:other,name:'Wrong branch class'}]},
 branches,branchId:chosen,active:()=>active,manager:true,owner:true,errorText:()=>'',requestInvite:async body=>{sent.push(body);return {status:'invite_requested'}}});
await wait();
assert.equal(calls[0][1].p_branch_id,chosen);
assert.ok(get(root,'<strong>Fixture applicant</strong>'));assert.equal(get(root,'Other branch applicant'),undefined);
assert.ok(get(root,'Accepted · ready to enrol'));
get(root,'Enrol').click();await wait();await wait();
assert.ok(get(root,'Current stage: Accepted'));
assert.ok(get(root,'Enrol accepted applicant'));
get(root,'Review full application').click();await wait();
const branch=get(root,'Branch').children[0];assert.equal(branch.disabled,true);assert.equal(branch.value,chosen);assert.equal(get(branch,'Other branch'),undefined);
const klass=get(root,'Class in the selected branch').children[0];assert.equal(get(klass,'Wrong branch class'),undefined);
klass.value=cls;
all(root).find(n=>n.type==='checkbox').checked=true;
const enrolForm=all(root).find(n=>n.tag==='form'&&get(n,'Enrol student'));
await enrolForm.submit();
assert.equal(calls.find(c=>c[0]==='schools_enrol_admission_record')[1].p_student_email_confirmed,true);
assert.equal(calls.find(c=>c[0]==='schools_enrol_admission_record')[1].p_class_id,null);
assert.deepEqual(sent,[]);
assert.ok(get(root,'Enrolled. Student number: ST-0101010101. No invitation was sent.'));
await get(root,'Request student invitation').click();
assert.deepEqual(sent,[{kind:'student',student_id:student,email:'student@example.invalid'}]);
assert.ok(get(root,'Invitation accepted for sending. Email delivery has not been verified.'));
active=false;cleanup();assert.equal(root.children.length,0);
const intake=new El('div');
mountAdmissions(intake,{rpc:async(name)=>name==='schools_admissions_list'?[{...row,stage:'interview'}]:{...row,stage:'interview'},readClasses:()=>[],
 branches,manager:false,owner:false,active:()=>true,errorText:()=>''});
await wait();get(intake,'Review application').click();await wait();
assert.equal(get(intake,'Previous school'),undefined);
assert.ok(get(intake,'Current stage: Interview'));
assert.equal(get(intake,'Save stage'),undefined); // Reception cannot approve an interview.
assert.equal(get(all(intake).find(n=>n.className==='admission-wizard'),'Accepted'),undefined);
assert.equal(get(intake,'Request student invitation'),undefined);
assert.ok(school); // Fixture's workspace wrapper supplies its school, not the editing component.
console.log('Admissions DOM: branch scope, authorized history, generated enrolment, and explicit-only student invite passed.');

const wizard=new El('div');const savedCalls=[],fileCalls=[],listScopes=[];
mountAdmissions(wizard,{rpc:async(method,args)=>{
 if(method==='schools_admissions_list'){listScopes.push(args);return [];}
 if(method==='schools_save_admission_details'){savedCalls.push(args);return {...row,stage:'enquiry',details:args.p_details};}
 throw Error('Unexpected RPC');
},readClasses:async b=>[{id:cls,branch_id:b,name:'Grade 8'},{id:student,branch_id:other,name:'Wrong branch class'}],branches,branchId:chosen,manager:true,owner:true,active:()=>true,errorText:()=>'',resultCard:async (...args)=>{fileCalls.push(args);return {enabled:false,stored:false};}});
await wait();get(wizard,'New admission').click();await wait();
const dialog=all(wizard).find(n=>n.tag==='dialog');assert.equal(dialog.open,true);
assert.ok(get(wizard,'Step 1 of 3: Class and branch'));
assert.equal(get(wizard,'Wrong branch class'),undefined);
assert.equal(fileCalls.length,0);
get(wizard,'Next').click();assert.ok(get(wizard,'Choose a class in the selected branch before continuing.'));
const intended=get(wizard,'Class applying for').children[0];intended.value=cls;intended.handlers.change?.();
get(wizard,'Next').click();assert.ok(get(wizard,'Step 2 of 3: Student and guardian'));
get(wizard,'Applicant name').children[0].value='Fiction Student';
get(wizard,'Next').click();assert.ok(get(wizard,'Step 3 of 3: Previous education and results'));
assert.ok(get(wizard,'For Grade 8, ask for the Grade 7 result card. Record the student’s actual previous grade if different.'));
get(wizard,'Previous grade').children[0].value='Grade 7';
assert.equal(get(wizard,'Previous academic year'),undefined);
const summary=get(wizard,'Previous result summary (optional)').children[0];
assert.equal(summary.required,false);assert.match(summary.placeholder,/Grade 7 passed/);
const wizardForm=all(dialog).find(n=>n.tag==='form');
await wizardForm.submit();await wait();
assert.equal(savedCalls.length,1);assert.equal(savedCalls[0].p_details.intended_class_id,cls);
assert.equal(savedCalls[0].p_details.previous_grade,'Grade 7');assert.equal(Object.hasOwn(savedCalls[0].p_details,'previous_academic_year'),false);assert.equal(savedCalls[0].p_details.previous_result_summary,null);
assert.deepEqual(fileCalls,[['status',aid]]);
assert.equal(get(wizard,'Upload private result PDF'),undefined);
assert.ok(get(wizard,'Private PDF transfer is not enabled. No file was uploaded.'));
assert.equal(get(wizard,'Request student invitation'),undefined);
const stageFilter=get(root,'History status');
assert.equal(stageFilter,undefined); // The prior component was disposed.
const newHistoryFilter=get(wizard,'History status').children[0];
newHistoryFilter.value='accepted';newHistoryFilter.handlers.change();await wait();
assert.ok(listScopes.some(a=>a.p_status==='pending'));assert.equal(listScopes.at(-1).p_stage,'accepted');assert.equal(listScopes.at(-1).p_status,null);
assert.deepEqual(newHistoryFilter.children.map(o=>o.textContent),['All','Inquiry','Applied','Interview','Accepted','Rejected','Enrolled']);
newHistoryFilter.value='enrolled';newHistoryFilter.handlers.change();await wait();assert.equal(listScopes.at(-1).p_stage,'enrolled');

const pipeline=new El('div');let current='interview',advanced=[],destination=[];
mountAdmissions(pipeline,{rpc:async(method,args)=>{
 if(method==='schools_admissions_list')return [{...row,stage:current}];
 if(method==='schools_admission_details')return {...row,stage:current};
 if(method==='schools_save_admission_details'){advanced.push(args);current=args.p_stage;return {...row,stage:current};}
 if(method==='schools_enrol_admission_record'){current='enrolled';return {...row,stage:current,student_id:student,student_number:'ST-101'};}
 throw Error(method);
},readClasses:async()=>[{id:cls,branch_id:chosen,name:'Year 7'}],branches,branchId:chosen,manager:true,owner:true,active:()=>true,errorText:()=>'',openStudent:(...args)=>destination.push(args)});
await wait();get(pipeline,'Review application').click();await wait();
const move=all(pipeline).find(n=>n.className?.includes('admission-stage-action'));
get(move,'Change stage').children[0].value='accepted';await move.submit();await wait();
assert.deepEqual(advanced[0],{p_branch_id:chosen,p_applicant_name:row.applicant_name,p_stage:'accepted',p_admission_id:aid,p_revision:'r1',p_details:{}});
assert.ok(get(pipeline,'Current stage: Accepted'));
const finalEnrol=all(pipeline).find(n=>n.tag==='form'&&get(n,'Enrol student'));
await finalEnrol.submit();assert.deepEqual(destination,[[student,'ST-101']]);
assert.equal(get(pipeline,'Request student invitation'),undefined);
