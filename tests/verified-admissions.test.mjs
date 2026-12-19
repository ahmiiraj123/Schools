import test from 'node:test';
import assert from 'node:assert/strict';
import {mountVerifiedAdmissionWizard,verifiedAdmissionStep} from '../school-verified-admissions.mjs';
const branch={id:'10000000-0000-0000-0000-000000000001',name:'North Campus'};
test('guardian or adult self-attestation and a school branch are required',()=>{
 const model={contact_name:' Guardian ',applicant_type:'guardian',eligibility_confirmed:true,applicant_name:' Example Child ',intended_grade:' 4 ',branch_id:branch.id};
 assert.deepEqual(verifiedAdmissionStep(1,model),{contact_name:'Guardian',applicant_type:'guardian',eligibility_confirmed:true});
 assert.equal(verifiedAdmissionStep(1,{...model,eligibility_confirmed:false}),null);
 assert.equal(verifiedAdmissionStep(2,model,[]),null);
 assert.deepEqual(verifiedAdmissionStep(2,model,[branch]),{applicant_name:'Example Child',intended_grade:'4',branch_id:branch.id});
});
class Element{
 constructor(tag,doc){this.tagName=tag;this.ownerDocument=doc;this.children=[];this.dataset={};this.listeners={};this.attributes={};}
 append(e){e.parentElement=this;this.children.push(e)}
 replaceChildren(){this.children=[]}
 setAttribute(k,v){this.attributes[k]=v}
 addEventListener(k,v){this.listeners[k]=v}
 all(){return [this,...this.children.flatMap(x=>x.all())]}
}
const doc={createElement(t){return new Element(t,this)},querySelector(){return null}};doc.head=doc.createElement('head');
test('no contact or child inputs before a verified email; draft resumes and submits',async()=>{
 const root=doc.createElement('section');
 let model={},calls=[];
 const props={branches:[branch],readDraft:async()=>({draft:{}}),saveDraft:async(step,data)=>{calls.push([step,data]);model={...model,...data};return {draft:model}},submit:async data=>{calls.push(data);return {status:'submitted',application_number:'APP-100'}}};
 assert.equal(await mountVerifiedAdmissionWizard(root,props),false);
 assert.equal(root.children.length,0);
 await mountVerifiedAdmissionWizard(root,{...props,verifiedEmail:'guardian@example.test'});
 const node=name=>root.all().find(x=>x.name===name);
 const form=()=>root.all().find(x=>x.tagName==='form');
 const submit=()=>form().listeners.submit({preventDefault(){}});
 assert.equal(node('applicant_name'),undefined);
 node('contact_name').value='Example Guardian';node('applicant_type').value='guardian';node('eligibility_confirmed').checked=true;
 await submit();
 assert.equal(calls[0][0],1);
 node('applicant_name').value='Example Child';node('branch_id').value=branch.id;node('intended_grade').value='Grade 4';
 await submit();
 assert.equal(calls[1][0],2);
 node('previous_school').value='Previous School';node('previous_grade').value='Grade 3';await submit();
 assert.equal(calls[2][0],3);
 assert.equal(calls[2][1].previous_school,'Previous School');
 node('confirmed').checked=true;await submit();
 assert.deepEqual(calls[3],{confirmed:true});
 assert.ok(root.all().some(x=>x.textContent==='Application reference: APP-100'));
});
