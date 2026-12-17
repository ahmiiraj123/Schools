import test from 'node:test';
import assert from 'node:assert/strict';
import {renderAutoReferencePaper} from '../school-paper-reference.mjs';
class E{constructor(tag){this.tag=tag;this.children=[];this.attributes={};}append(...items){this.children.push(...items)}setAttribute(k,v){this.attributes[k]=v;}}
const doc={createElement:tag=>new E(tag)};
const flat=e=>[e,...e.children.flatMap(flat)];
const example={title:'Half Yearly Examination',subject:'maths',className:'VIII',start:'09:00',end:'12:00',date:'2026-12-17',maxMarks:'4',instructions:'1. All questions are compulsory.\nWrite clearly.',letterhead:{address:'Fixture road',phone:'',email:''},format:{identity:true,showMarks:true,numbering:'continuous'},sections:[
 {name:'Section A — Multiple Choice',total:'2',questions:[{type:'mcq',text:'Choose the value.',marks:'2',options:['1','2'],correct:'2'}]},
 {name:'Section B — Short Answer',total:'2',questions:[{type:'free',text:'Explain your answer.',marks:'2',options:['Never show']}]}
]};
test('reference paper has school header, exam details, fields, numbered instructions/sections, no answer keys',()=>{
 const p=renderAutoReferencePaper(doc,example,{schoolName:'Fixture School',subjects:[{id:'maths',name:'Maths'}],logo:null});
 const all=flat(p),txt=all.map(x=>x.textContent??'').join('\n');
 for(const x of ['Fixture School','Fixture road','Half Yearly Examination','Max. Marks','3 Hours','9:00 AM','12:00 PM','Student’s Name:','Roll No.:','Section:','General Instructions:','All questions are compulsory.','Section A — Multiple Choice','(2 × 1 = 2 Marks)','Q1.','(a) 1','(b) 2','Q2.','Explain your answer.'])assert.ok(txt.includes(x),x);
 assert.ok(!txt.includes('Never show'));assert.ok(!txt.includes('Sunrise Public School'));
});
test('only provided safe logo appears, optional contacts absent, and per-section numbering preserved',()=>{
 const x={...example,letterhead:{},format:{...example.format,identity:false,numbering:'sections',showMarks:false}};
 const clean=flat(renderAutoReferencePaper(doc,x,{schoolName:'Other',subjects:[]}));
 assert.equal(clean.filter(n=>n.textContent==='Q1.').length,2);
 assert.ok(!clean.some(n=>n.textContent==='Student’s Name:'||n.textContent==='[2]'));
 assert.ok(!clean.some(n=>n.tag==='img'));
});
