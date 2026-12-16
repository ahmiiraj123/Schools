import assert from 'node:assert/strict';
import {makeSlipPdf,slipData,mountPaymentOptions,mountBankSettings,rpcc} from '../bank-payments.mjs';
const id='b6513b11-6380-4280-bb58-0d6c76c4818e';
const data={configured:true,school_name:'Example (North)',invoice_label:'Autumn activity',invoice_reference:'INV-001',
 invoice_id:id,reference:'BANK123',currency:'GBP',outstanding_minor:12345,due_date:'2026-12-22',recipient_name:'Test School (Trust) Ltd',
 sort_code:'001122',account_number:'00110022',instructions:'Use your reference'};
const date=new Date('2026-12-16T03:04:05Z');
const data2=slipData(data,id);
assert.equal(data2.amount,'£123.45');assert.equal(data2.sort,'00-11-22');assert.equal(data2.account,'00110022');
for(const mod of [{configured:false},{outstanding_minor:0},{currency:'EUR'},{account_number:110022},{recipient_name:'Test 学校'},{invoice_id:'wrong'}])
 assert.equal(slipData({...data,...mod},id),null);
const bytes=makeSlipPdf(data,id,date);
assert.deepEqual(bytes,makeSlipPdf(data,id,date));
const pdf=Buffer.from(bytes).toString('ascii');
assert.match(pdf,/^%PDF-1\.4/);
for(const field of ['BANK123','INV-001','00110022','UNPAID','NOT A RECEIPT','2026-12-16 03:04 UTC','00-11-22'])assert.ok(pdf.includes(field),field);
assert.ok(pdf.includes('Test School \\050Trust\\051 Ltd'));
const at=Number(/startxref\n(\d+).*?%%EOF/s.exec(pdf)[1]);
const xref=pdf.slice(at).split('\n');assert.equal(xref[0],'xref');
for(let i=1;i<=6;i++){const pos=Number(xref[i+2].slice(0,10));assert.equal(pdf.slice(pos,pos+7),i+' 0 obj');}
const tail=pdf.slice(pdf.indexOf('6 0 obj'));
assert.equal(+/\/Length (\d+)/.exec(tail)[1],tail.split('stream\n')[1].length-3); // prefix 'end' before 'endstream'
class Element {
 constructor(tag){this.tag=tag;this.children=[];this.handlers={};this.isConnected=true;this.dataset={};this.value='';this.disabled=false;}
 append(e){this.children.push(e)}
 replaceChildren(){this.children=[]}
 setAttribute(k,v){this[k]=v}
 addEventListener(k,f){this.handlers[k]=f}
 click(){if(this.tag==='a')downloads.push(this);return this.handlers.click?.({preventDefault(){}})}
 remove(){}
}
globalThis.document={createElement:tag=> new Element(tag)};
const tick=()=>new Promise(r=>setImmediate(r));
const walk=x=>[x,...x.children.flatMap(walk)];
const label=(root,text)=>walk(root).find(x=>x.textContent===text);
let downloads=[], calls=[], config={...data};
const current=()=>true;
const call=async(name,args)=>{calls.push([name,args]);return config};
const pane=new Element('section');
mountPaymentOptions(pane,{invoiceId:id,call,current,schoolLabel:'Example School',invoiceReference:'INV-001'});
await tick();
assert.equal(label(pane,'Pay by card (not available)').disabled,true);
assert.equal(label(pane,'Pay at school').tag,'summary');
assert.equal(label(pane,'Invoice reference: INV-001').tag,'p');
const button=label(pane,'Download bank payment slip (PDF)');assert.equal(button.disabled,false);
config={...data,outstanding_minor:0};await button.click();
assert.equal(button.disabled,true);assert.equal(downloads.length,0);
assert.equal(calls.length,2);assert.ok(calls.every(([name,args])=>name===rpcc.slip&&args.p_invoice_id===id));
const none=new Element('section');mountPaymentOptions(none,{invoiceId:id,call,current});
await tick();assert.equal(label(none,'Download bank payment slip (PDF)').disabled,true);
const fresh=new Element('section');config={...data};mountPaymentOptions(fresh,{invoiceId:id,call,current});await tick();
const oldTimeout=globalThis.setTimeout;
globalThis.setTimeout=(f)=>{f();return 0};await label(fresh,'Download bank payment slip (PDF)').click();globalThis.setTimeout=oldTimeout;
assert.equal(downloads[0].download,'school-bank-payment-slip.pdf');
assert.equal(label(fresh,'Bank slip downloaded. No payment was made.').tag,'p');
const setup=new Element('section');config={configured:false};await mountBankSettings(setup,{current,call});
assert.equal(calls.at(-1)[0],rpcc.get);
assert.equal(label(setup,'Disable bank payment slips').disabled,true);
console.log('Bank payment options, owner setup mount and deterministic PDF structure passed.');
