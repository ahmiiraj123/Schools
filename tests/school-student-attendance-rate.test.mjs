import assert from 'node:assert/strict';
import test from 'node:test';
import {mountStudentAttendanceRate} from '../school-student-attendance-rate.mjs';
class N{constructor(tag){this.tag=tag;this.ownerDocument=doc;this.children=[];this.events={};this.attrs={};}
append(...kids){this.children.push(...kids);}replaceChildren(...kids){this.children=kids;}
setAttribute(k,v){this.attrs[k]=v;}addEventListener(key,fn){this.events[key]=fn;}}
const doc={createElement:tag=>new N(tag)};
const all=n=>[n,...n.children.flatMap(all)];
const find=(node,text)=>all(node).find(n=>n.textContent===text);
const tick=()=>new Promise(r=>setImmediate(r));
const jan={period:'month',today:'2026-01-17',start_date:'2026-01-01',end_date:'2026-01-31',present:0,late:0,absent:1,attendance_percent:0};
test('0% is not treated as empty, future dates not in range, and navigation resists tampering',async()=>{
 const root=new N('main'),args=[];
 await mountStudentAttendanceRate(root,{current:()=>true,call:async(_,p)=>{
  args.push(p);if(p.p_anchor==='2025-12-31')return {...jan,start_date:'2025-12-01',end_date:'2025-12-31'};
  return jan;
 }});
 assert.ok(find(root,'0%'));assert.ok(find(root,'1 Jan 2026 – 17 Jan 2026'));assert.equal(find(root,'Next period').disabled,true);
 find(root,'Next period').events.click();assert.equal(args.length,1);
 find(root,'Previous period').events.click();await tick();
 assert.equal(args.at(-1).p_anchor,'2025-12-31');assert.equal(find(root,'Next period').disabled,false);
});
test('switching filters protects against stale responses and excused-only periods do not become 0%',async()=>{
 const root=new N('main'),args=[];let resume;
 const initial=mountStudentAttendanceRate(root,{current:()=>true,call:async(_,p)=>{
  args.push(p);if(p.p_period==='month')return new Promise(resolve=>{resume=resolve;});
  return {...jan,period:p.p_period,absent:0,excused:5,attendance_percent:null};
 }});
 find(root,'Weekly').events.click();await tick();assert.equal(args.at(-1).p_period,'week');
 resume(jan);await initial;
 assert.ok(find(root,'No attendance counted for this period. Excused and unmarked days are not counted.'));
 assert.ok(!find(root,'0%'));
 find(root,'Yearly').events.click();await tick();assert.equal(args.at(-1).p_period,'year');
 assert.equal(find(root,'Yearly').attrs['aria-pressed'],'true');
});

test('attendance trend keeps recorded zero but skips groups without evidence',async()=>{
 const root=new N('main');
 await mountStudentAttendanceRate(root,{current:()=>true,call:async()=>({...jan,trend:[
  {start_date:'2026-01-01',attended:0,marked:0},
  {start_date:'2026-01-08',attended:0,marked:1},
  {start_date:'2026-01-15',attended:1,marked:2},
  {start_date:'2026-01-22',attended:1,marked:1}
 ]})});
 assert.ok(find(root,'Attendance trend'));
 assert.deepEqual(all(root).filter(n=>n.tag==='progress').map(n=>n.value),[0,50]);
});
