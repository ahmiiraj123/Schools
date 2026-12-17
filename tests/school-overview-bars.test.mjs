import {test} from 'node:test';
import assert from 'node:assert/strict';
import {overviewBars} from '../school-overview-bars.mjs';

test('bars display named values on a shared bounded scale',()=>{
 const html=overviewBars('Attendance',[['Present',3],['Absent',1],['Late',0]]);
 assert.match(html,/aria-label="Attendance"/);
 assert.match(html,/width:100.00%/);
 assert.match(html,/width:33.33%/);
 assert.match(html,/width:0.00%/);
 assert.match(html,/Absent/);
});
test('mixed missing and zero remain distinct; all missing is empty',()=>{
 assert.match(overviewBars('Today',[['Unknown',null],['None',0]]),/Unknown.*?—.*?None.*?>0</s);
 assert.match(overviewBars('Today',[['Unknown',null]]),/No data recorded/);
});
test('percentage bars respect explicit scale and labels are escaped',()=>{
 const html=overviewBars('<img>',[['<b>',60]],{maximum:100,suffix:'%'});
 assert.match(html,/width:60.00%/);
 assert.match(html,/60%/);
 assert.doesNotMatch(html,/<img>|<b>/);
});

import {resultPercent} from '../school-overview-bars.mjs';
import {mountParentOverview} from '../school-parent-overview.mjs';
test('marks are percentages only for graded, valid scores',()=>{
 assert.equal(resultPercent({marks:'30',max_marks:50,status:'pass'}),60);
 assert.equal(resultPercent({marks:0,max_marks:50,status:'fail'}),0);
 for(const row of [{marks:0,max_marks:0,status:'fail'},{marks:48,max_marks:40,status:'pass'},{marks:0,max_marks:50,status:'missed'}])assert.equal(resultPercent(row),null);
});
test('parent view requests marks only for linked students in its roster',async ()=>{
 class Node{
  constructor(){this.children=[];this.textContent='';this.innerHTML='';}
  append(...nodes){this.children.push(...nodes);}
  replaceChildren(...nodes){this.children=[...nodes];}
  addEventListener(){}
 }
 const root=new Node();root.ownerDocument={createElement:()=>new Node()};
 const requests=[];
 await mountParentOverview(root,{current:()=>true,go(){},loadRoster:async()=>({roster:[{student_id:'linked',display_name:'Linked child',status:'excused'}]}),
 loadResults:async id=>{requests.push(id);return [{title:'Maths',marks:4,max_marks:5,status:'pass'}];}});
 const show=n=>[n.textContent,n.innerHTML,...n.children.map(show)].join(' ');
 assert.deepEqual(requests,['linked']);
 assert.match(show(root),/Attendance today: Excused/);
 assert.match(show(root),/80%/);
});
