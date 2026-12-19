import assert from 'node:assert/strict';
import {mountParentFees,parentBankAvailable} from '../school-parent-fees.mjs';
const id=n=>'12345678-1234-1234-1234-'+String(n).padStart(12,'0');
class Node{
 constructor(doc,tag){this.ownerDocument=doc;this.tag=tag;this.children=[];this.events={};this.dataset={};}
 append(...nodes){for(const n of nodes){n.parent=this;this.children.push(n);}if(this.tag==='select'&&!this.value)this.value=nodes[0]?.value;}
 replaceChildren(...nodes){this.children=[];this.append(...nodes);}
 addEventListener(name,fn){this.events[name]=fn;}
 setAttribute(){}
 showModal(){this.open=true;}
 close(){this.open=false;this.events.close?.();}
 remove(){if(this.parent)this.parent.children=this.parent.children.filter(x=>x!==this);}
}
const doc={createElement(tag){return new Node(this,tag);},querySelector(){return null;}};
doc.head=doc.createElement('head');const root=doc.createElement('main');
const flatten=n=>[n,...n.children.flatMap(flatten)];const get=label=>flatten(root).find(n=>n.tag==='button'&&n.textContent===label);
const wait=()=>new Promise(r=>setImmediate(r));
const open=async label=>{await get(label).events.click();await wait();};
const money={currency:'GBP',minor_digits:2,amount_minor:1000,paid_minor:0,outstanding_minor:1000};
const bank={account:'synthetic',country:'GB'};
const base={...money,invoice_id:id(2),student_id:id(1),reference:'QA',issuer_name:'Example School',student_name:'Example Child',bank};
assert.equal(parentBankAvailable({...base,bank:null}),false);
assert.equal(parentBankAvailable({...base,outstanding_minor:0}),false);
const paid={...money,id:id(3),billing_month:'2025-12-01',paid_minor:1000,outstanding_minor:0};
let state=base;const calls=[],saved=[];
await mountParentFees(root,{active:()=>true,
 read:async s=>s?{totals:[],bills:[{...money,id:id(2),billing_month:'2026-01-01'},paid],has_more:false}:{children:[{student_id:id(1),display_name:'Child'}]},
 readDocument:async (s,i)=>{calls.push([s,i]);return state;},
 saveDocument:async (d,b)=>{saved.push([d.invoice_id,b]);return true;}
});
assert.equal(flatten(root).filter(n=>n.textContent==='Payment options').length,1);
assert.equal(flatten(root).filter(n=>n.textContent==='Invoice').length,2);
await open('Invoice');
assert.ok(get('Download invoice (PDF)'));assert.equal(get('Download challan (PDF)'),undefined);
await open('Download invoice (PDF)');
assert.deepEqual(saved,[[id(2),false]]);
await open('Close');
state={...base,bank:null};
await open('Payment options');
assert.equal(get('Download challan (PDF)'),undefined);
await open('Close');state=base;
await open('Payment options');
assert.ok(get('Download challan (PDF)'));
state={...base,outstanding_minor:0};
await open('Download challan (PDF)');
assert.deepEqual(saved,[[id(2),false]]);
assert.equal(get('Payment options'),undefined);
assert.ok(calls.every(x=>x[0]===id(1)&&x[1]===id(2)));
console.log('PASS: same child invoice, downloads separated, no challan unless configured and unpaid, paid recheck blocks download.');
