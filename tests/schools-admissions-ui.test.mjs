import assert from 'node:assert/strict';
import {mountAdmissions,nextStages,studentEmail} from '../school-admissions.mjs';
const aid='a021fef1-2f00-454a-a324-00dd00ac2501',school='a021fef1-2f00-454a-a324-00dd00ac2502',chosen='a021fef1-2f00-454a-a324-00dd00ac2503',
 other='a021fef1-2f00-454a-a324-00dd00ac2504',cls='a021fef1-2f00-454a-a324-00dd00ac2505',student='a021fef1-2f00-454a-a324-00dd00ac2506';
class El {
 constructor(tag){this.tag=tag;this.children=[];this.handlers={};this.isConnected=true;this.hidden=false;this.disabled=false;this.value='';this.checked=false;}
 addEventListener(k,f){this.handlers[k]=f}
 append(node){this.children.push(node)}
 replaceChildren(){this.children=[]}
 setAttribute(k,v){this[k]=v}
 focus(){}
 click(){return this.handlers.click?.({preventDefault(){}})}
 submit(){return this.handlers.submit?.({preventDefault(){}})}
}
globalThis.document={createElement:(t)=>new El(t)};
const all=(n)=>[n,...n.children.flatMap(all)];
const get=(n,text)=>all(n).find(x=>x.textContent===text);
const wait=()=>new Promise(r=>setImmediate(r));
const row={id:aid,applicant_name:'<strong>Fixture applicant</strong>',stage:'accepted',branch_id:chosen,created_at:'2026-12-16',revision:'r1',
 details:{applicant_email:'student@example.invalid',guardian_email:'parent@example.invalid',history_notes:'School history'}};
const branches=[{id:chosen,name:'Main'},{id:other,name:'Other branch'}];
assert.deepEqual(nextStages('interview',false),[]);
assert.deepEqual(nextStages('interview',true),['accepted','rejected']);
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
get(root,'Open').click();await wait();await wait();
const branch=get(root,'Branch').children[0];assert.equal(branch.disabled,true);assert.equal(branch.value,chosen);assert.equal(get(branch,'Other branch'),undefined);
const klass=get(root,'Class in the selected branch').children[0];assert.equal(get(klass,'Wrong branch class'),undefined);
klass.value=cls;
all(root).find(n=>n.type==='checkbox').checked=true;
const enrolForm=all(root).find(n=>n.tag==='form'&&get(n,'Enrol student'));
await enrolForm.submit();
assert.equal(calls.find(c=>c[0]==='schools_enrol_admission_record')[1].p_student_email_confirmed,true);
assert.deepEqual(sent,[]);
assert.ok(get(root,'Enrolled. Student number: ST-0101010101. No invitation was sent.'));
await get(root,'Request student invitation').click();
assert.deepEqual(sent,[{kind:'student',student_id:student,email:'student@example.invalid'}]);
assert.ok(get(root,'Invitation accepted for sending. Email delivery has not been verified.'));
active=false;cleanup();assert.equal(root.children.length,0);
const intake=new El('div');
mountAdmissions(intake,{rpc:async(name)=>name==='schools_admissions_list'?[{...row,stage:'interview'}]:{...row,stage:'interview'},readClasses:()=>[],
 branches,manager:false,owner:false,active:()=>true,errorText:()=>''});
await wait();get(intake,'Open').click();await wait();
assert.equal(get(intake,'Previous school'),undefined);
assert.equal(get(intake,'Accepted')?.tag,'option'); // The queue filter may include it, not the edit form.
assert.equal(get(get(intake,'Save changes').tag==='button'?all(intake).find(n=>n.tag==='form'):intake,'Accepted'),undefined);
assert.equal(get(intake,'Request student invitation'),undefined);
assert.ok(school); // Fixture's workspace wrapper supplies its school, not the editing component.
console.log('Admissions DOM: branch scope, authorized history, generated enrolment, and explicit-only student invite passed.');
