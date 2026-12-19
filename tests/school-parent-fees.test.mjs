import {mountParentFees} from '../school-parent-fees.mjs';
import assert from 'node:assert/strict';
class Node {
 constructor(doc,tag){this.ownerDocument=doc;this.tag=tag;this.children=[];this.dataset={};this.events={};}
 append(...items){this.children.push(...items);if(this.tag==='select'&&!this.value)this.value=items[0]?.value;}
 replaceChildren(...items){this.children=items;}
 setAttribute(){}
 addEventListener(name,fn){this.events[name]=fn;}
}
const doc={createElement(tag){return new Node(this,tag);},querySelector(){return null;}};
doc.head=doc.createElement('head');
const root=doc.createElement('main'),ids=['12345678-1234-1234-1234-123456789010','12345678-1234-1234-1234-123456789011'];
const all=(n)=>[n,...n.children.flatMap(all)];
const text=()=>all(root).map(n=>n.textContent).filter(Boolean).join(' ');
let resolveOld,pauseOld=false;
const data=label=>({totals:[{currency:'GBP',minor_digits:2,outstanding_minor:'1200'}],bills:[{label,billing_month:'2026-01-01',due_date:'2026-01-28',currency:'GBP',minor_digits:2,amount_minor:1200,paid_minor:0,outstanding_minor:1200}],has_more:false});
await mountParentFees(root,{active:()=>true,read:async(id)=>{
 if(id===null)return {children:ids.map((student_id,i)=>({student_id,display_name:'Child '+i}))};
 if(id===ids[0]&&pauseOld)return new Promise(r=>{resolveOld=r;});
 return data(id===ids[0]?'First bill':'Second bill');
}});
assert.match(text(),/Total Due/);assert.match(text(),/Monthly Billing/);assert.match(text(),/First bill/);
assert.doesNotMatch(text(),/Payment options|Pay now/);
const selector=all(root).find(n=>n.tag==='select');
pauseOld=true;selector.events.change();
selector.value=ids[1];selector.events.change();
await new Promise(r=>setImmediate(r));
resolveOld(data('Stale first child'));
await new Promise(r=>setImmediate(r));
assert.match(text(),/Second bill/);assert.doesNotMatch(text(),/First bill|Stale first child/);
console.log('Parent fees mount: linked student selector, read-only billing, and stale child switch passed.');
