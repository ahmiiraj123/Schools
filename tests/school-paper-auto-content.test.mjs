import test from 'node:test';
import assert from 'node:assert/strict';
import {normalizeAutoSections,autoMarkTotals,autoMarkMinor,formatAutoMinor,validateAutoPaper,mountAutoPaperContent} from '../school-paper-auto-content.mjs';
const data=[{name:'Section A',total:'0.30',questions:[{text:'First',marks:'0.1'},{type:'mcq',text:'Second',marks:'0.20',options:['One','Two']}]}];
test('legacy drafts normalize as free responses, without creating answer keys',()=>{
 assert.deepEqual(normalizeAutoSections([{name:'Old',questions:[{text:'Legacy',marks:'1'}]}]),[{name:'Old',total:'',questions:[{type:'free',text:'Legacy',marks:'1',options:[]}]}]);
});
test('decimal totals use integer hundredths with strict precision',()=>{
 assert.deepEqual(autoMarkTotals(data),{sectionComputedMinor:[30],sectionStatedMinor:[30],computedMinor:30,statedMinor:30});
 assert.equal(formatAutoMinor(30),'0.3');assert.equal(autoMarkMinor('1.002'),null);assert.equal(autoMarkMinor('0'),0);
 assert.equal(validateAutoPaper(data,'0.3'),'');
});
test('section and global differences, missing marks and MCQ validation are distinct',()=>{
 assert.match(validateAutoPaper(data,'80'),/80 maximum marks.*0.3/);
 assert.match(validateAutoPaper([{...data[0],total:'20'}],'80'),/Section A states 20 marks.*0.3/);
 assert.match(validateAutoPaper([{...data[0],questions:[{text:'X',marks:''}]}],'1'),/question 1 needs marks/);
 assert.match(validateAutoPaper([{...data[0],questions:[{type:'mcq',text:'X',marks:'0.3',options:['','B']}]}],'0.3'),/completed answer options/);
 assert.match(validateAutoPaper(data,'0'),/positive maximum/);
 assert.equal(validateAutoPaper([{name:'One',total:'1',questions:[{text:'Zero',marks:'0'},{text:'One',marks:'1'}]}],'1'),'');
});
class N{
 constructor(tag){this.tag=tag;this.kids=[];this.events={};this.classList={toggle(){}};}
 append(...nodes){this.kids.push(...nodes);} replaceChildren(...nodes){this.kids=nodes;}
 setAttribute(){} addEventListener(type,cb){this.events[type]=cb;} focus(){}
}
const walk=n=>[n,...n.kids.flatMap(walk)];
test('editing text keeps the active node and reducing a filled question count is confirmed',()=>{
 const sections=normalizeAutoSections(data),root=new N('main'),doc={head:new N('head'),createElement:t=>new N(t),querySelector:()=>null};root.ownerDocument=doc;
 let changes=0,asked=0;
 mountAutoPaperContent(root,{sections,onChange:()=>changes++,confirmReduction:()=>{asked++;return false;}});
 const box=walk(root).find(n=>n.tag==='textarea');box.value='Edited';box.events.input();
 assert.ok(walk(root).includes(box));assert.equal(sections[0].questions[0].text,'Edited');assert.equal(changes,1);
 const count=walk(root).find(n=>n.tag==='label'&&n.textContent==='Number of questions').kids[0];count.value='1';count.events.change();
 assert.equal(asked,1);assert.equal(sections[0].questions.length,2);assert.equal(count.value,'2');
});
