import test from 'node:test';
import assert from 'node:assert/strict';
import {mountSchoolRecruitment} from '../school-recruitment.mjs';
class N{
 constructor(tag,doc){this.tag=tag;this.ownerDocument=doc;this.nodes=[];this.attrs={};this.events={};this.style={};this.value='';this.textContent='';}
 append(...nodes){this.nodes.push(...nodes);}
 replaceChildren(...nodes){this.nodes=nodes;}
 setAttribute(k,v){this.attrs[k]=v;}
 addEventListener(k,fn){this.events[k]=fn;}
 showModal(){this.open=true;}
 close(){this.open=false;this.events.close?.();}
 focus(){}
}
const doc={createElement(tag){return new N(tag,doc);}};
const all=n=>[n,...n.nodes.flatMap(all)];
const text=(root,s)=>all(root).find(n=>n.textContent===s);
const tick=()=>new Promise(resolve=>setImmediate(resolve));
const vacancy={id:'61000000-0000-0000-0000-000000000111',title:'Fixture Teacher',role:'teacher',location:'Test branch',description:'Synthetic',closing_date:'2099-06-20',status:'draft',updated_at:'2026-12-17T00:00:00Z',application_count:1};
const application={id:'61000000-0000-0000-0000-000000000112',name:'Example Applicant',email:'synthetic@example.org',message:'Synthetic',status:'received',updated_at:vacancy.updated_at,review_notes:''};
test('publishes only after explicit confirmation and forwards optimistic version',async()=>{
 const root=doc.createElement('main'),calls=[];
 await mountSchoolRecruitment(root,{call:async(action,input)=>{calls.push([action,input]);return action==='vacancies'?[vacancy]:{id:vacancy.id};}});
 text(root,'Publish vacancy').events.click();assert.deepEqual(calls.map(([action])=>action),['vacancies']);
 await text(root,'Publish on careers site').events.click();await tick();
 assert.deepEqual(calls.find(([action])=>action==='publish')[1],{id:vacancy.id,updated_at:vacancy.updated_at});
});
test('loads contact details only in applications modal and records manual review',async()=>{
 const root=doc.createElement('main'),calls=[];
 await mountSchoolRecruitment(root,{call:async(action,input)=>{
  calls.push([action,input]);return action==='vacancies'?[vacancy]:action==='applications'?[application]:{id:application.id};
 }});
 assert.equal(text(root,application.email),undefined);
 await text(root,'View applications').events.click();await tick();
 const dialog=all(root).find(n=>n.tag==='dialog');assert.ok(dialog.open);assert.ok(text(dialog,application.email));
 const form=all(dialog).find(n=>n.tag==='form');const select=all(form).find(n=>n.tag==='select');select.value='reviewing';
 await form.events.submit({preventDefault(){}});await tick();
 assert.deepEqual(calls.find(([action])=>action==='review')[1],{id:application.id,status:'reviewing',review_notes:'',updated_at:application.updated_at});
 text(dialog,'Close').events.click();assert.equal(text(dialog,application.email),undefined);
});
