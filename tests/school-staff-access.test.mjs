import test from 'node:test';
import assert from 'node:assert/strict';
import {staffAccessActions,mountStaffSalaryEditor} from '../school-staff-access.mjs';
const id=n=>'00000000-0000-4000-8000-00000000000'+n;
const row=(n,role,active=true)=>({user_id:id(n),role,active});
test('staff profile protects self, owners, learners and mixed owner memberships',()=>{
 const owner=row(1,'owner'),mixed=row(1,'receptionist'),teacher=row(2,'teacher'),inactive=row(3,'support_staff',false),self=row(4,'administrator'),parent=row(5,'parent'),staff=row(6,'accountant');
 const rows=[owner,mixed,teacher,inactive,self,parent,staff],opts={rows,userId:id(4),canRemove:true,canSalary:true};
 for(const p of [owner,mixed,self,parent])assert.deepEqual(staffAccessActions(p,opts),{toggle:false,changeRole:false,remove:false,salary:false});
 assert.deepEqual(staffAccessActions(inactive,{...opts,canRemove:false}),{toggle:true,changeRole:false,remove:false,salary:false});
 assert.deepEqual(staffAccessActions(inactive,opts),{toggle:true,changeRole:false,remove:true,salary:false});
 assert.deepEqual(staffAccessActions(teacher,opts),{toggle:true,changeRole:true,remove:false,salary:false});
 assert.deepEqual(staffAccessActions(staff,opts),{toggle:true,changeRole:true,remove:false,salary:true});
});
class N{
 constructor(tag){this.tag=tag;this.value='';this.textContent='';this.kids=[];this.events={};}
 append(...items){this.kids.push(...items);} replaceChildren(...items){this.kids=items;}
 setAttribute(){} addEventListener(k,fn){this.events[k]=fn;} contains(node){return all(this).includes(node);}
}
const all=n=>[n,...n.kids.flatMap(all)];
test('salary editor sends precise amount and unrounded revision through scoped callback',async()=>{
 const doc={createElement:t=>new N(t),head:new N('head'),querySelector:()=>null};
 const root=new N('main');root.ownerDocument=doc;
 const calls=[];
 const initial={configured:true,basis:'monthly',rate_minor:80000,currency:'GBP',minor_digits:2,updated_at:'2026-12-17T12:00:00.123456Z'};
 await mountStaffSalaryEditor(root,{load:async()=>initial,save:async payload=>{calls.push(payload);return {...initial,...payload};}});
 assert.ok(!all(root).some(n=>n.tag==='option'&&n.value==='per_period'));
 const form=all(root).find(n=>n.tag==='form');all(form).find(n=>n.tag==='input').value='900.25';
 await form.events.submit({preventDefault(){}});
 assert.deepEqual(calls,[{basis:'monthly',currency:'GBP',rate_minor:90025,updated_at:'2026-12-17T12:00:00.123456Z'}]);
});
