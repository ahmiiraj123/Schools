import assert from 'node:assert/strict';
import {mountPayroll} from '../school-payroll.mjs';
class Node{
 constructor(tag){this.tag=tag;this.kids=[];this.events={};this.attrs={};this.dataset={};this.isConnected=true;}
 append(...n){this.kids.push(...n);} replaceChildren(...n){this.kids=n;}
 addEventListener(k,f){this.events[k]=f;} setAttribute(k,v){this.attrs[k]=v;}
 insertBefore(n,p){this.kids.splice(this.kids.indexOf(p),0,n);}
}
globalThis.document={createElement:tag=>new Node(tag)};
const find=(n,fn)=>fn(n)?n:n.kids.map(k=>find(k,fn)).find(Boolean);
const btn=(r,txt)=>find(r,n=>n.tag==='button'&&n.textContent===txt);
const root=new Node('main');const reads=[];let attemptedCatalog=false;
await mountPayroll(root,{schoolId:'school',canPrepare:true,canOpenTeachers:true,api:async p=>{reads.push(p);return [];},rpc:async()=>{},mountPayRules:async()=>{attemptedCatalog=true;}});
assert.equal(reads.length,1);
assert.equal(attemptedCatalog,false);
assert.equal(btn(root,'Pay rules'),undefined);
assert.equal(btn(root,'Open Teachers').dataset.target,'Teachers');
console.log('Payroll offers existing pay runs with no rule catalog or teacher assignment picker.');
