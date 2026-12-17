import assert from 'node:assert/strict';
import {mountPayroll} from '../school-payroll.mjs';
class Node{
 constructor(tag){this.tag=tag;this.kids=[];this.events={};this.attrs={};this.isConnected=true;}
 append(...n){this.kids.push(...n);} replaceChildren(...n){this.kids=n;}
 addEventListener(k,f){this.events[k]=f;} setAttribute(k,v){this.attrs[k]=v;}
 insertBefore(n,p){this.kids.splice(this.kids.indexOf(p),0,n);}
}
globalThis.document={createElement:tag=>new Node(tag)};
const find=(n,fn)=>fn(n)?n:n.kids.map(k=>find(k,fn)).find(Boolean);
const btn=(r,txt)=>find(r,n=>n.tag==='button'&&n.textContent===txt);
const root=new Node('main');const reads=[];let rules=null;
await mountPayroll(root,{schoolId:'school',canPrepare:true,api:async p=>{reads.push(p);return [];},rpc:async()=>{},mountPayRules:async(node,active)=>{rules=active;node.append(new Node('rule-editor'));}});
assert.equal(reads.length,0,'manage pay rules without loading payroll runs');
assert.ok(rules());
btn(root,'Pay runs').events.click();await new Promise(r=>setImmediate(r));
assert.equal(reads.length,1);assert.equal(rules(),false);
btn(root,'Pay rules').events.click();await new Promise(r=>setImmediate(r));
assert.equal(reads.length,1);assert.ok(rules());
console.log('Payroll rules are independent from pay runs and default without a teacher picker.');
