import test from 'node:test';
import assert from 'node:assert/strict';
import {parsePayrollMinor,proportionalDeduction,mountPayrollRuleCatalog,mountTeacherSalary} from '../school-payroll-rule-templates.mjs';
test('parse currency precisely; reject overprecision, zero base and invalid notation',()=>{
 assert.equal(parsePayrollMinor('12.34',2),1234);assert.equal(parsePayrollMinor('7',0),7);
 assert.equal(parsePayrollMinor('0',2),null);assert.equal(parsePayrollMinor('0',2,true),0);
 for(const v of ['1.001','1e3','-1','2,00',''])assert.equal(parsePayrollMinor(v,2),null);
});
test('config previews scale independent day and hour deductions with integer half-up rounding',()=>{
 assert.equal(proportionalDeduction(2400,120000,180000),3600);
 assert.equal(proportionalDeduction(300,120000,180000),450);
 assert.equal(proportionalDeduction(1,2,1),1);
 assert.equal(proportionalDeduction(null,10,20),null);
});
class N {
 constructor(tag){this.tag=tag;this.ownerDocument=doc;this.kids=[];this.events={};this.value='';this.textContent='';this.classList={add(){}};}
 append(...children){this.kids.push(...children);} replaceChildren(...children){this.kids=children;}
 addEventListener(k,v){this.events[k]=v;} setAttribute(){} contains(n){return tree(this).includes(n);}
}
const doc={head:null,createElement:t=>new N(t),querySelector:()=>null};doc.head=new N('head');
const tree=n=>[n,...n.kids.flatMap(tree)];
const find=(root,tag,text)=>tree(root).find(n=>n.tag===tag&&n.textContent===text);
const change=(root,label,value)=>{const node=find(root,'label',label).kids[0];node.value=value;node.events.input?.();};
const template={id:'tpl',name:'Monthly rule',basis:'monthly',currency:'GBP',minor_digits:2,rate_minor:120000,deduction_day_minor:2400,deduction_hour_minor:300,active:true,updated_at:'template-rev'};
test('catalog saves reusable rates and has no teacher selector',async()=>{
 const root=new N('root'),calls=[];let docs=[];
 await mountPayrollRuleCatalog(root,{currency:'GBP',list:async()=>docs,save:async payload=>{calls.push(payload);docs=[template];}});
 assert.equal(find(root,'label','Teacher'),undefined);
 find(root,'button','Create pay rule').events.click();
 change(root,'Rule name','Monthly rule');change(root,'Base salary / rate (GBP)','1200');change(root,'Deduction per day (GBP)','24');
 await tree(root).find(n=>n.tag==='form').events.submit({preventDefault(){}});
 assert.equal(calls[0].input.rate_minor,120000);assert.equal(calls[0].input.deduction_day_minor,2400);assert.equal(calls[0].id,null);
});
test('teacher salary sends template revision and exact override without modifying legacy',async()=>{
 const root=new N('root'),calls=[];
 await mountTeacherSalary(root,{currency:'GBP',list:async()=>[template],load:async()=>({configured:false}),loadLegacy:async()=>({configured:true,rate_minor:4500,basis:'per_day',currency:'GBP'}),save:async p=>{calls.push(p);}});
 const select=find(root,'label','Pay rule template').kids[0];select.value='tpl';select.events.change();
 change(root,'Individual base salary / rate override','1800');
 await tree(root).find(n=>n.tag==='form').events.submit({preventDefault(){}});
 assert.deepEqual(calls,[{template_id:'tpl',override_rate_minor:180000,updated_at:null,template_updated_at:'template-rev'}]);
});
