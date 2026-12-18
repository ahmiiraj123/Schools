import test from 'node:test';
import assert from 'node:assert/strict';
import {studentCalendarCells,lessonShares,lessonBackground,mountStudentAttendanceCalendar} from '../school-student-attendance-calendar.mjs';
const day='2026-12-18',counts={present:2,absent:1,excused:1,late:0,unmarked:0};
test('mixed color stops are proportional and all-present/all-absent remain solid',()=>{
 assert.deepEqual(lessonShares(counts).map(x=>[x.status,x.percent]),[['present',50],['absent',25],['excused',25]]);
 assert.match(lessonBackground(counts),/0% 50%.*50% 75%.*75% 100%/);
 assert.equal(lessonBackground({...counts,present:0,absent:4,excused:0}),'#fee2e2');
 assert.equal(studentCalendarCells('2026-12',[{date:day,status:'present',lesson_counts:counts}],day).find(x=>x?.date===day).display,'mixed');
});
const node=(tag='div')=>({tag,ownerDocument:{createElement:node},events:{},children:[],attrs:{},style:{},
 append(...items){this.children.push(...items)},replaceChildren(...items){this.children=items},setAttribute(k,v){this.attrs[k]=v},
 addEventListener(k,f){this.events[k]=f},focus(){this.focused=true}});
const all=n=>[n,...n.children.flatMap(all)];
test('selecting a date asks for that date and lists repeated subjects as different lessons',async()=>{
 const root=node();const calls=[];
 await mountStudentAttendanceCalendar(root,{rpc:async(name,args)=>{
  calls.push([name,args]);
  if(name==='schools_my_attendance_summary')return {period:'month',start_date:'2026-12-01',today:day,time_zone:'Europe/London',days:[{date:day,status:'present',lesson_counts:counts}]};
  return {date:day,time_zone:'Europe/London',lessons:[
   {subject:'Maths',begins_at:day+'T09:00:00Z',ends_at:day+'T10:00:00Z',status:'present'},
   {subject:'Maths',begins_at:day+'T11:00:00Z',ends_at:day+'T12:00:00Z',status:'absent'}
  ]};
 }});
 const pick=all(root).find(n=>n.tag==='button'&&n.attrs['aria-label']?.includes('2 Present, 1 Absent, 1 Excused'));
 await pick.events.click();
 assert.deepEqual(calls.at(-1),['schools_my_attendance_day',{p_day:day}]);
 assert.equal(all(root).filter(n=>n.textContent==='Maths').length,2);
 assert.ok(all(root).some(n=>n.textContent==='09:00 – 10:00'));
 assert.ok(all(root).some(n=>n.textContent==='11:00 – 12:00'));
 assert.equal(pick.attrs['aria-pressed'],'true');
});
