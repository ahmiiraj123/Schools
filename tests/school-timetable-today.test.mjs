import test from 'node:test';
import assert from 'node:assert/strict';
import {mountTodayTimetable} from '../school-timetable-today.mjs';
const doc={createElement(tag){return {tag,ownerDocument:doc,kids:[],events:{},append(...nodes){this.kids.push(...nodes)},replaceChildren(...nodes){this.kids=nodes},setAttribute(){},addEventListener(event,fn){this.events[event]=fn}};}};
const nodes=node=>[node,...node.kids.flatMap(nodes)];
const texts=node=>nodes(node).map(n=>n.textContent).filter(Boolean);
const tick=()=>new Promise(resolve=>setImmediate(resolve));
const day={today:'2026-12-16',time_zone:'America/New_York',server_now:'2026-12-17T02:15:00Z',rolling_active:true};
const period=(subject,starts,ends)=>({subject_name:subject,class_name:'Grade 8',room:'R1',branch_name:'Fixture branch',begins_at:starts,ends_at:ends});
test('school-local Today includes finished, in-progress, and upcoming periods, never another date',async()=>{
 const root=doc.createElement('main');
 const dispose=mountTodayTimetable(root,{viewer:'teacher',call:async()=>({...day,periods:[
  period('Yesterday','2026-12-16T04:00:00Z','2026-12-16T04:59:00Z'),
  period('Finished lesson','2026-12-16T14:00:00Z','2026-12-16T15:00:00Z'),
  period('Live lesson','2026-12-17T02:00:00Z','2026-12-17T03:00:00Z'),
  period('Evening lesson','2026-12-17T03:00:00Z','2026-12-17T04:00:00Z'),
  period('Tomorrow','2026-12-17T05:00:00Z','2026-12-17T06:00:00Z')
 ]})});
 await tick();const content=texts(root);dispose();
 for(const expected of ['Today','Finished lesson','Finished','Live lesson','In progress','Evening lesson','Upcoming','Grade 8 · Fixture branch · Room R1'])assert.ok(content.includes(expected),expected);
 assert.ok(!content.includes('Yesterday')&&!content.includes('Tomorrow'));
});
test('inactive and empty days are distinct, and student timetable omits teacher branch detail',async()=>{
 for(const [running,periods,expected] of [[false,[],'No active timetable in your view.'],[true,[],'No periods are scheduled for your class today.'],[true,[period('Science','2026-12-16T15:00:00Z','2026-12-16T16:00:00Z')],'Grade 8 · Room R1']]){
  const root=doc.createElement('main');
  const dispose=mountTodayTimetable(root,{viewer:'student',call:async()=>({...day,rolling_active:running,periods})});
  await tick();assert.ok(texts(root).includes(expected));assert.ok(texts(root).every(s=>!s.includes('Fixture branch')));dispose();
 }
});
test('a response after navigation cannot paint the timetable',async()=>{
 const root=doc.createElement('main');let finish;
 const dispose=mountTodayTimetable(root,{call:()=>new Promise(resolve=>{finish=resolve;})});
 dispose();finish({...day,periods:[period('Science','2026-12-16T15:00:00Z','2026-12-16T16:00:00Z')]});
 await tick();assert.ok(!texts(root).includes('Science'));
});
