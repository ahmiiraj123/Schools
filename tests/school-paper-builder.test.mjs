import test from 'node:test';
import assert from 'node:assert/strict';
import {normalizePaper,paperDetails,renderPaper} from '../school-paper-builder.mjs';
const flat=n=>[n,...n.kids.flatMap(flat)];
class Node{
 constructor(tag){this.tag=tag;this.textContent='';this.kids=[];this.attrs={};}
 append(...items){this.kids.push(...items);}
 setAttribute(k,v){this.attrs[k]=v;}
 removeAttribute(k){delete this.attrs[k];} focus(){this.focused=true;}
}
const dom={createElement:t=>new Node(t),createElementNS:(_,t)=>new Node(t)};
const subjects=[{id:'1',name:'Physics'}];
const doc=(x={})=>normalizePaper({version:1,subject:'1',start:'09:00',end:'10:30',...x});
test('guided paper is numbered, prefilled and calculates valid time and marks',()=>{
 const m=doc({title:'Final',maxMarks:'7.5',sections:[{name:'Section A',total:'7.5',questions:[{text:'First',marks:'4.5'},{text:'Second',marks:'3'}]}]});
 assert.deepEqual(paperDetails(m,subjects),{subject:'Physics',minutes:90,total:7.5});
 assert.equal(paperDetails({...m,end:'08:00'},subjects).minutes,null);
 const nodes=flat(renderPaper(dom,m,{schoolName:'Our School',subjects,timeZone:'Asia/Karachi'}));
 assert.ok(nodes.some(n=>n.textContent==='Our School'));assert.ok(nodes.some(n=>n.textContent==='Q1.'));assert.ok(nodes.some(n=>n.textContent==='Q2.'));
 assert.ok(nodes.some(n=>n.textContent==='1 Hour 30 Minutes'));assert.ok(nodes.some(n=>n.textContent==='7.5'));
});
test('draft text stays text and manual headings, runs, lists, table and graph render safely',()=>{
 const m=doc({mode:'manual',blocks:[
  {kind:'heading',text:'<img onerror=x>',bold:true},{kind:'paragraph',text:'Example',marks:[{start:0,end:2,style:'italic'}]},
  {kind:'bullet',text:'One'},{kind:'bullet',text:'Two'},{kind:'number',text:'Three'},
  {kind:'table',cells:[['<b>','Second'],['X','Y']]},{kind:'line',points:[{label:'A',value:'2'},{label:'B',value:'-1'}]},
  {kind:'script',text:'must not be accepted'}]});
 const nodes=flat(renderPaper(dom,m));
 assert.ok(nodes.some(n=>n.textContent==='<img onerror=x>'));assert.ok(!nodes.some(n=>['script','img'].includes(n.tag)));
 assert.ok(nodes.some(n=>n.tag==='em'));assert.ok(nodes.some(n=>n.tag==='ul'&&n.kids.length===2));assert.ok(nodes.some(n=>n.tag==='ol'));
 assert.ok(nodes.some(n=>n.tag==='th'&&n.textContent==='<b>'));assert.ok(nodes.some(n=>n.tag==='polyline'));
});
test('owner can create, save and reopen an editable draft through callbacks',async()=>{
 const {mountPaperBuilder}=await import('../school-paper-builder.mjs');
 class Interactive extends Node{
  constructor(tag){super(tag);this.ownerDocument=browser;this.listeners={};this.dataset={};this.classList={add(){},remove(){},toggle(){}};}
  addEventListener(k,fn){this.listeners[k]=fn;}
  replaceChildren(...items){this.kids=items;}
  scrollIntoView(){}
 }
 const browser={defaultView:{confirm:()=>true},querySelector:()=>null,createElement:t=>new Interactive(t),head:new Node('head')};
 const root=new Interactive('main'),calls=[],settled=[{id:'draft-1',title:'Saved paper',updated_at:'before'}];
 await mountPaperBuilder(root,{active:()=>true,schoolName:'School',timeZone:'UTC',subjects,list:async()=>settled,load:async id=>({id,title:'Saved paper',document:doc({title:'Saved paper'}),updated_at:'before'}),save:async payload=>{calls.push(payload);return {id:'draft-1',title:payload.title,document:payload.document,updated_at:'after'};}});
 const pick=(tag,txt)=>flat(root).find(n=>n.tag===tag&&n.textContent===txt);
 await pick('button','Saved paper').listeners.click();
 await new Promise(r=>setImmediate(r));
 const name=pick('label','Paper title').kids[0];name.value='Updated paper';name.listeners.input();
 await pick('button','Save private draft').listeners.click();
 assert.equal(calls[0].id,'draft-1');assert.equal(calls[0].updated_at,'before');
 assert.equal(calls[0].document.title,'Updated paper');assert.ok(pick('p','Private draft saved.'));
 await pick('button','New paper').listeners.click();assert.equal(pick('label','Paper title').kids[0].value,'');
 const details=flat(root).find(n=>n.className?.includes('paper-detail-card'));
 const content=flat(root).find(n=>n.className?.includes('paper-guided-editor'));
 const preview=flat(root).find(n=>n.className?.includes('paper-preview-panel'));
 assert.equal(details.hidden,false);assert.equal(content.hidden,true);assert.equal(preview.hidden,true);
 pick('button','Continue to paper content').listeners.click();
 const numberOfSections=pick('label','Number of sections').kids[0];numberOfSections.value='2';numberOfSections.listeners.change();
 assert.equal(flat(root).filter(n=>n.tag==='label'&&n.textContent==='Section heading').length,2);
 const questions=flat(root).filter(n=>n.tag==='label'&&n.textContent==='Number of questions')[1].kids[0];questions.value='3';questions.listeners.change();
 assert.ok(pick('strong','Question 3'));
 assert.equal(details.hidden,true);assert.equal(content.hidden,false);assert.equal(pick('button','2  Paper content').attrs['aria-current'],'step');
 const manual=flat(root).find(n=>n.tag==='button'&&n.kids.some(k=>k.textContent==='Manual formatting'));
 manual.listeners.click();
 assert.equal(manual.attrs['aria-pressed'],'true');assert.ok(flat(root).some(n=>n.className?.includes('paper-manual-editor')&&!n.hidden));
 assert.ok(flat(root).some(n=>n.attrs.contenteditable==='plaintext-only'),'blank Manual starts with a writable paragraph');
 pick('button','3  A4 preview').listeners.click();assert.equal(preview.hidden,false);
 assert.equal(pick('button','3  A4 preview').attrs['aria-current'],'step');

});

test('automatic paper settings support class, identity fields, marks visibility and continuous numbering',()=>{
 const model=normalizePaper({version:1,mode:'auto',title:'Paper',className:'Grade 8 A',
  format:{identity:true,showMarks:false,numbering:'continuous'},
  sections:[{name:'Section A',questions:[{text:'First',marks:'5'}]},{name:'Section B',questions:[{text:'Second',marks:'10'}]}]});
 const view=renderPaper(dom,model,{schoolName:'Fixture School'});
 const rendered=flat(view);
 assert.ok(rendered.some(n=>n.textContent?.includes('Grade 8 A')));
 assert.ok(rendered.some(n=>n.textContent?.includes('Student’s Name')));
 assert.ok(rendered.some(n=>n.textContent==='Q2.'));
 assert.ok(!rendered.some(n=>n.textContent==='[10]'));
});

test('Teacher builder filters linked choices, keeps branding read-only, and deletes a revisioned draft only after confirmation',async()=>{
 const {mountPaperBuilder}=await import('../school-paper-builder.mjs');
 class Interactive extends Node{
  constructor(tag){super(tag);this.ownerDocument=browser;this.listeners={};this.dataset={};this.classList={add(){},remove(){},toggle(){}};}
  addEventListener(k,fn){this.listeners[k]=fn;}
  replaceChildren(...items){this.kids=items;}
  scrollIntoView(){}
 }
 let confirm=false;
 const browser={defaultView:{confirm:()=>confirm},querySelector:()=>null,createElement:t=>new Interactive(t),head:new Node('head')};
 const root=new Interactive('main'),calls=[],items=[{id:'teacher-draft',title:'My paper',updated_at:'r1'}];
 await mountPaperBuilder(root,{active:()=>true,schoolName:'Fixture',timeZone:'UTC',teacherRestricted:true,
  subjects:[{id:'science',name:'Science'},{id:'maths',name:'Maths'}],classNames:['Grade 8','Grade 9'],
  classSubjects:[{class_name:'Grade 8',subject_ids:['science']},{class_name:'Grade 9',subject_ids:['maths']}],
  list:async()=>items,load:async()=>null,save:async()=>null,saveLetterhead:async()=>assert.fail('Teacher cannot edit school defaults'),
  remove:async payload=>{calls.push(payload);items.pop();return {deleted:true};}});
 const pick=(tag,txt)=>flat(root).find(n=>n.tag===tag&&n.textContent===txt);
 const input=label=>pick('label',label).kids[0];
 const subject=input('Subject'),cls=input('Class / grade');
 assert.deepEqual(subject.kids.map(o=>o.textContent),['Select subject','Science','Maths']);
 subject.value='maths';subject.listeners.input();
 cls.value='Grade 8';cls.listeners.input();
 assert.deepEqual(subject.kids.map(o=>o.textContent),['Select subject','Science']);
 assert.equal(subject.value,'');
 assert.ok(!pick('button','Save as school default'));
 assert.ok(!pick('label','School address'));
 assert.ok(pick('p','School branding is managed by the school owner.'));
 await pick('button','Delete draft').listeners.click();
 assert.deepEqual(calls,[]);
 confirm=true;
 await pick('button','Delete draft').listeners.click();
 assert.deepEqual(calls,[{id:'teacher-draft',updated_at:'r1'}]);
 assert.ok(pick('p','Private draft deleted.'));
 assert.ok(!pick('button','My paper'));
});
