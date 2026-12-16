import test from 'node:test';
import assert from 'node:assert/strict';
import {mountMembershipPlans,mountMembershipGate,majorToMinor,periodEnd,assignmentState,overlapsAssignment} from '../school-memberships.mjs';

class Element {
 constructor(tag,ownerDocument){this.tagName=tag;this.ownerDocument=ownerDocument;this.children=[];this._text='';this.parentNode=null;this.listeners={};this.dataset={};this.className='';this.checked=false;this.disabled=false;this.value='';}
 get textContent(){return this._text+this.children.map(c=>c.textContent).join('');}
 set textContent(v){this._text=v;this.children=[];}
 get firstChild(){return this.children[0];}
 get classList(){return {
   remove:(v)=>{this.className=this.className.split(' ').filter(x=>x!==v).join(' ');},
   add:(v)=>{this.className+=' '+v;},
 };}
 append(...items){this.children.push(...items);items.forEach(x=>x.parentNode=this);}
 prepend(...items){this.children.unshift(...items);items.forEach(x=>x.parentNode=this);}
 replaceChildren(...items){this.children.forEach(c=>c.parentNode=null);this.children=[];this.append(...items);}
 setAttribute(k,v){this[k]=v;}
 addEventListener(event,fn){this.listeners[event]=fn;}
 dispatch(event){return this.listeners[event]?.({preventDefault(){}});}
 remove(){if(this.parentNode){this.parentNode.children=this.parentNode.children.filter(e=>e!==this);this.parentNode=null;}}
 focus(){}
}
class Doc {
 constructor(){this.head=this.createElement('head');}
 createElement(tag){return new Element(tag,this);}
 querySelector(){return this.head.children.find(e=>e.tagName==='link');}
}
const all=(root,fn)=>[...(fn(root)?[root]:[]),...root.children.flatMap(c=>all(c,fn))];
const first=(root,tag)=>all(root,e=>e.tagName===tag)[0];
const button=(root,text)=>all(root,e=>e.tagName==='button'&&e.textContent===text)[0];
const plan=(id,status)=>({id,name:'Example '+id,status,currency:'GBP',price_minor:1049,billing_interval:'monthly',features:['Library']});
const list=[plan('active1','active'),plan('draft1','draft'),plan('archived1','archived')];
test('minor amounts, UTC date clamp, exclusive bounds',()=>{
 assert.equal(majorToMinor('10.49','GBP'),1049);
 assert.equal(majorToMinor('10.400','KWD'),10400);
 assert.equal(majorToMinor('250','JPY'),250);
 assert.throws(()=>majorToMinor('10.499','GBP'));
 assert.throws(()=>majorToMinor('-1','GBP'));
 assert.equal(periodEnd('2028-01-31','monthly'),'2028-02-29');
 assert.equal(periodEnd('2028-02-29','yearly'),'2029-02-28');
 const a={starts_on:'2027-01-01',ends_on:'2027-02-01'};
 assert.equal(overlapsAssignment([a],'2027-02-01','2027-04-01'),undefined);
 assert.equal(overlapsAssignment([a],'2027-01-29','2027-02-09'),a);
 assert.equal(assignmentState(a,'2027-02-01'),'Ended');
});
test('row modal binds only the selected school and excludes draft and archived plans',async()=>{
 const doc=new Doc(),root=doc.createElement('div'),calls=[];
 await mountMembershipPlans(root,{platform:true,schoolId:'tenant-A',schoolName:'Example Academy',schoolStatus:'active',assignmentOnly:true,
  rpc:async (name,args)=>{
   calls.push([name,args]);
   if(name==='schools_list_plans')return list;
   if(name==='schools_list_plan_assignments')return [];
   if(name==='schools_assign_plan')return 'saved';
   throw Error('Unexpected RPC');
  }});
 assert.match(root.textContent,/Membership for Example Academy/);
 assert.doesNotMatch(root.textContent,/Plan catalogue|Create a membership plan|Assignment history/);
 const options=first(root,'select');
 assert.deepEqual(options.children.map(o=>o.value),['','active1']);
 options.value='active1';
 const [start,end]=all(root,e=>e.tagName==='input'&&e.type==='date');
 start.value='2028-01-31';
 await options.dispatch('change');assert.equal(end.value,'2028-02-29');
 await first(root,'form').dispatch('submit');
 assert.deepEqual(calls.find(([name])=>name==='schools_assign_plan'),['schools_assign_plan',{
  p_school_id:'tenant-A',p_plan_id:'active1',p_starts_on:'2028-01-31',p_ends_on:'2028-02-29',p_trial:false,
 }]);
 assert.match(root.textContent,/No payment was taken/);
});
test('assignment conflict preserves its form and rejected requests are not reported as success',async()=>{
 const doc=new Doc(),root=doc.createElement('div');
 await mountMembershipPlans(root,{platform:true,schoolId:'tenant-A',assignmentOnly:true,
  rpc:async (name)=>{
   if(name==='schools_list_plans')return list;
   if(name==='schools_list_plan_assignments')return [];
   throw Error('Assignment overlaps existing entitlement');
  }});
 const select=first(root,'select');
 select.value='active1';await select.dispatch('change');
 await first(root,'form').dispatch('submit');
 assert.match(root.textContent,/Your selections are still here/);
 assert.doesNotMatch(root.textContent,/School membership saved/);
 assert.equal(first(root,'select').value,'active1');
 assert.equal(button(root,'Save school membership').disabled,false);
});
test('inactive school has no assign control; owner never fetches catalog or writes',async()=>{
 const doc=new Doc(),a=doc.createElement('div'),b=doc.createElement('div'),calls=[];
 await mountMembershipPlans(a,{platform:true,schoolId:'pending-school',schoolStatus:'pending',assignmentOnly:true,
  rpc:async name=>name==='schools_list_plans'?list:[]});
 assert.match(a.textContent,/only be assigned to active schools/);
 assert.equal(first(a,'select'),undefined);
 await mountMembershipPlans(b,{schoolId:'owner-school',
  api:async path=>{calls.push(path);return [];},rpc:async (name,args)=>{calls.push([name,args]);return [];}});
 assert.match(b.textContent,/Read-only/);
 assert.equal(first(b,'form'),undefined);
 assert.match(calls[0],/school_id=eq.owner-school/);
 assert.deepEqual(calls[1],['schools_current_plan',{p_school_id:'owner-school'}]);
});
test('a tier only fills a local draft; store writes exactly the selected features and never activates',async()=>{
 const doc=new Doc(),root=doc.createElement('div'),calls=[];
 await mountMembershipPlans(root,{platform:true,rpc:async (name,args)=>{
  calls.push([name,args]);return name==='schools_list_plans'?[]:'new-draft';
 }});
 await button(root,'Use Growth').dispatch('click');
 assert.equal(calls.length,1);
 const f=first(root,'form'), inputs=all(f,n=>n.tagName==='input');
 assert.equal(inputs[0].value,'Growth');inputs[1].value='29.99';
 await f.dispatch('submit');
 const [_name,value]=calls.find(([name])=>name==='schools_save_plan');
 assert.equal(value.p_name,'Growth');assert.equal(value.p_price_minor,2999);
 assert.equal(value.p_plan_id,null);assert.ok(value.p_features.includes('Fees and bank payment slips'));
 assert.ok(!calls.some(([name])=>name==='schools_assign_plan'||name==='schools_set_plan_status'));
});

test('owner requests a plan without granting access; pending and scheduled cannot submit',async()=>{
 const doc=new Doc(),root=doc.createElement('div'),requests=[];let refreshes=0;
 const mount=gate=>mountMembershipGate(root,{gate,request:async id=>requests.push(id),refresh:()=>refreshes++});
 mount({state:'none',can_request:true,plans:[list[0]]});
 assert.match(root.textContent,/Choose a membership/);
 first(root,'select').value='active1';
 await first(root,'form').dispatch('submit');
 assert.deepEqual(requests,['active1']);assert.equal(refreshes,1);
 mount({state:'pending',can_request:false,plans:[list[0]]});
 assert.match(root.textContent,/Awaiting approval/);assert.equal(first(root,'form'),undefined);
 mount({state:'scheduled',assignment:{starts_on:'2028-01-01'},can_request:false});
 assert.match(root.textContent,/Access starts/);assert.equal(first(root,'form'),undefined);
 mount({state:'none',can_request:false});
 assert.match(root.textContent,/Ask your school owner/);assert.equal(first(root,'form'),undefined);
});
test('super admin upgrade targets existing assignment and approval targets request',async()=>{
 const doc=new Doc(),root=doc.createElement('div'),calls=[];
 const ass={...plan('assignment-a','active'),plan_name:'Basic',plan_id:'basic',starts_on:'2022-01-01',ends_on:'2099-12-01'};
 await mountMembershipPlans(root,{platform:true,schoolId:'school-a',schoolStatus:'active',assignmentOnly:true,approvalWorkflow:true,rpc:async(name,args)=>{
   if(name==='schools_list_plans')return list;
   if(name==='schools_list_plan_assignments')return [ass];
   if(name==='schools_admin_membership_requests')return [{id:'request-a',school_id:'school-a',school_name:'Fixture Academy',plan_id:'active1',plan_name:'Essential',status:'pending',starts_on:'2090-12-16',ends_on:'2091-01-16'}];
   if(name==='schools_admin_manage_membership'){calls.push(args);return {};}throw Error('Unexpected RPC');
 }});
 assert.doesNotMatch(root.textContent,/Assign a membership/);
 const upgrade=all(root,e=>e.tagName==='form'&&!!button(e,'Change or upgrade plan'))[0];
 first(upgrade,'select').value='active1';
 await upgrade.dispatch('submit');
 assert.deepEqual(calls[0],{p_school_id:'school-a',p_action:'upgrade',p_plan_id:'active1',p_assignment_id:'assignment-a'});
 const approval=all(root,e=>e.tagName==='form'&&!!button(e,'Approve request'))[0];
 await approval.dispatch('submit');
 assert.equal(calls[1].p_request_id,'request-a');assert.equal(calls[1].p_action,'approve');
 assert.deepEqual(calls[1],{p_school_id:'school-a',p_action:'approve',p_request_id:'request-a'});
 assert.equal(first(approval,'input'),undefined);
 assert.match(root.textContent,/Requested start: 16 Dec 2090 · End: 16 Jan 2091/);
});

test('same-month resume uses original assignment and hides ordinary approval',async()=>{
 const doc=new Doc(),root=doc.createElement('div'),calls=[];
 const today=new Date().toISOString().slice(0,10);
 const original={...plan('assignment-a','active'),plan_name:'Basic',plan_id:'basic',starts_on:today.slice(0,7)+'-01',ends_on:periodEnd(today,'monthly'),ended_at:today+'T00:15:00Z'};
 await mountMembershipPlans(root,{platform:true,schoolId:'school-a',schoolStatus:'active',assignmentOnly:true,approvalWorkflow:true,rpc:async(name,args)=>{
   if(name==='schools_list_plans')return list;
   if(name==='schools_list_plan_assignments')return [original];
   if(name==='schools_admin_membership_requests')return [{id:'request-a',school_id:'school-a',plan_id:'active1',plan_name:'Essential',status:'pending',starts_on:today,ends_on:periodEnd(today,'monthly'),resume_assignment:original}];
   if(name==='schools_admin_manage_membership'){
     calls.push(args);
     return {};
   }
   throw Error('Unexpected RPC');
 }});
 const getForm=label=>all(root,e=>e.tagName==='form'&&!!button(e,label))[0];
 assert.equal(getForm('Approve request'),undefined);
 assert.match(root.textContent,/Approve by reusing the existing membership/);
 await getForm('Approve and resume existing membership').dispatch('submit');
 assert.deepEqual(calls[0],{p_school_id:'school-a',p_action:'approve_resume',p_assignment_id:'assignment-a',p_request_id:'request-a'});
 const direct=getForm('Resume existing membership');first(direct,'select').value='active1';
 await direct.dispatch('submit');
 assert.deepEqual(calls[1],{p_school_id:'school-a',p_action:'resume',p_plan_id:'active1',p_assignment_id:'assignment-a'});
});

test('expired requests show fixed term and can be declined but never approved',async()=>{
 const doc=new Doc(),root=doc.createElement('div'),calls=[];
 await mountMembershipPlans(root,{platform:true,approvalWorkflow:true,requestsOnly:true,rpc:async(name,args)=>{
   if(name==='schools_list_plans')return list;
   if(name==='schools_admin_membership_requests')return [{id:'old-request',school_id:'school-a',plan_id:'active1',status:'pending',starts_on:'2000-12-16',ends_on:'2001-01-16'}];
   if(name==='schools_admin_manage_membership'){calls.push(args);return {};}
 }});
 assert.match(root.textContent,/request has expired/);
 assert.match(root.textContent,/Requested start: 16 Dec 2000 · End: 16 Jan 2001/);
 assert.equal(button(root,'Approve request'),undefined);
 assert.equal(button(root,'Approve and resume existing membership'),undefined);
 assert.ok(button(root,'Decline request'));
 assert.equal(calls.length,0);
});

test('known calendar conflict without a resumable assignment shows review guidance only',async()=>{
 const doc=new Doc(),root=doc.createElement('div'),calls=[];
 const today=new Date().toISOString().slice(0,10);
 await mountMembershipPlans(root,{platform:true,approvalWorkflow:true,requestsOnly:true,rpc:async(name,args)=>{
   if(name==='schools_list_plans')return list;
   if(name==='schools_admin_membership_requests')return [{id:'pending-request',school_id:'school-a',plan_id:'active1',status:'pending',starts_on:today,ends_on:periodEnd(today,'monthly'),started_this_month:true,resume_assignment:null}];
   if(name==='schools_admin_manage_membership'){calls.push(args);return {};}
 }});
 assert.match(root.textContent,/Review the school’s membership history/);
 assert.equal(button(root,'Approve request'),undefined);
 assert.equal(button(root,'Approve and resume existing membership'),undefined);
 assert.ok(button(root,'Decline request'));
 assert.equal(calls.length,0);
});

test('approval can reuse a term from the request month even after the UTC month changes',async()=>{
 const doc=new Doc(),root=doc.createElement('div');
 const current=new Date(), priorStart=new Date(Date.UTC(current.getUTCFullYear(),current.getUTCMonth()-1,1)).toISOString().slice(0,10);
 const today=current.toISOString().slice(0,10);
 await mountMembershipPlans(root,{platform:true,approvalWorkflow:true,requestsOnly:true,rpc:async name=>{
   if(name==='schools_list_plans')return list;
   if(name==='schools_admin_membership_requests')return [{id:'request',school_id:'school-a',plan_id:'active1',status:'pending',starts_on:priorStart,ends_on:periodEnd(today,'monthly'),resume_assignment:{id:'assignment',plan_name:'Basic',starts_on:priorStart,ends_on:periodEnd(today,'monthly'),ended_at:today+'T00:00:00Z'}}];
 }});
 assert.ok(button(root,'Approve and resume existing membership'));
 assert.equal(button(root,'Approve request'),undefined);
});

test('requests only stays separate from the plan catalogue and signals after a decision',async()=>{
 const doc=new Doc(),root=doc.createElement('div');
 const today=new Date().toISOString().slice(0,10);
 let pending=true,notified=0;
 await mountMembershipPlans(root,{platform:true,approvalWorkflow:true,requestsOnly:true,onRequestChange:()=>notified++,rpc:async(name)=>{
   if(name==='schools_list_plans')return list;
   if(name==='schools_admin_membership_requests')return pending?[{id:'request',school_id:'school-a',plan_id:'active1',status:'pending',starts_on:today,ends_on:periodEnd(today,'monthly')}]:[];
   if(name==='schools_admin_manage_membership'){pending=false;return {};}
 }});
 assert.match(root.textContent,/Membership approvals/);
 assert.doesNotMatch(root.textContent,/Plan catalogue|Create a membership plan/);
 await first(root,'form').dispatch('submit');
 assert.match(root.textContent,/No pending requests/);assert.equal(notified,1);
});
