import assert from 'node:assert/strict';
import test from 'node:test';
import {mountStudentPerformance} from '../school-student-performance.mjs';
class N{constructor(tag){this.tag=tag;this.ownerDocument=doc;this.children=[];this.events={};}
append(...kids){this.children.push(...kids);}replaceChildren(...kids){this.children=kids;}
setAttribute(){}addEventListener(event,listener){this.events[event]=listener;}}
const doc={createElement:tag=>new N(tag)};
const all=n=>[n,...n.children.flatMap(all)];
const find=(node,text)=>all(node).find(n=>n.textContent===text);
const tick=()=>new Promise(r=>setImmediate(r));
const row={student_id:'sid',title:'Maths quiz',source:'online',status:'fail',marks:0,max_marks:10,assessment_date:'2026-12-14'};
test('marks graph distinguishes a scored zero from a missed assessment',async()=>{
 const root=new N('main'),requests=[];
 await mountStudentPerformance(root,{studentId:'sid',branchId:'bid',current:()=>true,call:async(...args)=>{
  requests.push(args);return [{...row,title:'Missed practice',marks:null,status:'missed'},row,{...row,title:'Spanish class test',source:'physical',status:'pass',marks:'8.5'}];}});
 assert.deepEqual(requests,[['schools_assessment_performance',{p_student_id:'sid',p_branch_id:'bid',p_limit:100,p_offset:0}]]);
 assert.deepEqual(all(root).filter(n=>n.tag==='progress').map(n=>n.value),[85,0]);
 assert.ok(find(root,'Fail · 0 / 10'));assert.ok(find(root,'Pass · 8.5 / 10'));assert.ok(find(root,'Missed'));
});
test('pages history with the same student scope and keeps the latest graph',async()=>{
 const root=new N('main'),offsets=[];
 await mountStudentPerformance(root,{studentId:'sid',current:()=>true,call:async(_,params)=>{
  offsets.push(params.p_offset);return params.p_offset?[row]:Array(11).fill(row);}});
 find(root,'Older results').events.click();await tick();
 assert.deepEqual(offsets,[0,10]);assert.ok(find(root,'Previous results'));assert.ok(!find(root,'Older results'));
 assert.equal(all(root).filter(n=>n.tag==='progress').length,11);
});
test('refuses an inconsistent student response',async()=>{
 const root=new N('main');
 await mountStudentPerformance(root,{studentId:'sid',current:()=>true,call:async()=>[{...row,student_id:'different',title:'Private title'}]});
 assert.ok(!find(root,'Private title'));assert.ok(find(root,'Try again'));
});
test('suppresses late results after leaving the panel',async()=>{
 const root=new N('main');let active=true,resolve;
 const loading=mountStudentPerformance(root,{studentId:'sid',current:()=>active,call:()=>new Promise(r=>{resolve=r;})});
 active=false;resolve([row]);await loading;
 assert.ok(!find(root,'Maths quiz'));assert.ok(!find(root,'Score graph'));
});
test('own profile resolves student scope server-side',async()=>{
 const root=new N('main');let params;
 await mountStudentPerformance(root,{current:()=>true,call:async(_,args)=>{params=args;return [row];}});
 assert.equal(params.p_student_id,null);assert.ok(find(root,'Maths quiz'));
});
test('student Learning shows published physical results without a graph or another pupil selector',async()=>{
 const root=new N('main'),requests=[];
 await mountStudentPerformance(root,{view:'in_class',current:()=>true,call:async(...args)=>{
  requests.push(args);return [{...row,source:'physical',status:'pass',passing_marks:5,marks:5}];}});
 assert.deepEqual(requests,[['schools_my_in_class_results',{p_limit:11,p_offset:0}]]);
 assert.ok(find(root,'In-class test results'));assert.ok(find(root,'Pass · 5 / 10'));assert.ok(find(root,'Passing marks: 5'));
 assert.equal(all(root).filter(n=>n.tag==='progress').length,0);
});

test('performance summarizes the four assessment types without counting missing marks as zero',async()=>{
 const root=new N('main');
 const result=[
 {...row,source:'exam',status:'pass',marks:67,max_marks:100,title:'Midterm'},
 {...row,source:'assignment',status:'pass',marks:8,max_marks:10,title:'Essay'},
 {...row,status:'not_attempted',marks:null},
 {...row,source:'physical',status:'missed',marks:null,title:'Lab test'},
 ];
 await mountStudentPerformance(root,{studentId:'sid',current:()=>true,call:async()=>result});
 assert.ok(find(root,'Performance summary'));
 assert.ok(find(root,'73.5% average score'));
 const labels=all(root).map(n=>n.textContent??'').join('\n');
 for(const key of ['Exam','Assignment','Online quiz','In-class test'])assert.match(labels,new RegExp(key));
 assert.deepEqual(all(root).filter(n=>n.tag==='progress').map(n=>n.value),[80,67]);
});
