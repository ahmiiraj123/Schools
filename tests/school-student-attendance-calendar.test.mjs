import assert from 'node:assert/strict';
import test from 'node:test';
import {calendarMonthShift, studentCalendarCells, mountStudentAttendanceCalendar} from '../school-student-attendance-calendar.mjs';

test('Monday-first layout includes leap day and the correct neutral future and unmarked dates',()=>{
 const cells=studentCalendarCells('2028-02',[{date:'2028-02-01',status:'present'},{date:'2028-02-04',status:'absent'}],'2028-02-03');
 assert.equal(cells.length,30);assert.equal(cells[0],null);assert.equal(cells[1].date,'2028-02-01');
 assert.deepEqual(cells.slice(1,5).map(c=>c.status),['present','unmarked','unmarked','future']);
 assert.equal(cells.at(-1).number,29);
 assert.equal(calendarMonthShift('2027-12',1),'2028-01');assert.equal(calendarMonthShift('2028-01',-1),'2027-12');
 assert.equal(calendarMonthShift('0001-01',-1),null);
 assert.deepEqual(studentCalendarCells('2028-13',[],'2028-02-03'),[]);
});
const el=(tag='div')=>({tag,ownerDocument:{createElement:el},children:[],events:{},attrs:{},value:'',disabled:false,
 append(...items){this.children.push(...items);},replaceChildren(...items){this.children=items;},
 addEventListener(k,f){this.events[k]=f;},setAttribute(k,v){this.attrs[k]=v;},focus(){this.focused=true;}
});
const flat=root=>[root,...root.children.flatMap(flat)];
const find=(root,text)=>flat(root).find(n=>n.textContent===text);
const settle=()=>new Promise(resolve=>setImmediate(resolve));

test('calendar uses only current student RPC; school date, statuses and month navigation render',async()=>{
 const root=el(),requests=[];let current=true;
 await mountStudentAttendanceCalendar(root,{current:()=>current,rpc:async(name,args)=>{
  requests.push([name,args]);
  return {period:'month',start_date:args.p_anchor??'2026-12-01',today:'2026-12-04',time_zone:'Asia/Karachi',
   present:1,absent:1,late:1,excused:1,unmarked:0,days:['present','absent','late','excused'].map((status,i)=>({date:'2026-12-0'+(i+1),status}))};
 }});
 assert.deepEqual(requests,[['schools_my_attendance_summary',{p_period:'month',p_anchor:null}]]);
 assert.ok(find(root,'Attendance for December 2026 · school time zone: Asia/Karachi.'));
 assert.equal(find(root,'Next month').disabled,true);
 const dates=flat(root).filter(x=>x.className==='student-attendance-day');
 assert.equal(dates.length,31);assert.deepEqual(dates.slice(0,5).map(x=>x.attrs['data-status']),['present','absent','late','excused','future']);
 assert.equal(dates[3].attrs['aria-current'],'date');assert.equal(dates[4].attrs['aria-disabled'],'true');assert.match(dates[3].attrs['aria-label'],/Excused \/ approved leave/);
 find(root,'Previous month').events.click();await settle();
 assert.deepEqual(requests[1],['schools_my_attendance_summary',{p_period:'month',p_anchor:'2026-11-01'}]);
 assert.ok(find(root,'Attendance for November 2026 · school time zone: Asia/Karachi.'));
 assert.equal(find(root,'Next month').disabled,false);assert.equal(find(root,'Previous month').focused,true);
 const picker=flat(root).find(x=>x.tag==='input'),form=flat(root).find(x=>x.tag==='form');
 picker.value='2026-12';form.events.submit({preventDefault(){}});await settle();
 assert.equal(requests.at(-1)[1].p_anchor,'2026-12-01');
 current=false;find(root,'Previous month').events.click();await settle();assert.equal(requests.length,3);
});
