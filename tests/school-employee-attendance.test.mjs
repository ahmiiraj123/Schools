import test from 'node:test';
import assert from 'node:assert/strict';
import {employeeAttendancePayload,mountEmployeeAttendance} from '../school-employee-attendance.mjs';
const id=n=>'41000000-0000-0000-0000-'+String(n).padStart(12,'0');
const day='2026-12-15';
const people=[{employee_id:id(1),display_name:'Qasim Noor',staff_role:'teacher'},
 {employee_id:id(2),display_name:'Farah Khan',staff_role:'administrator'}];
const version='2026-12-15T15:00:00Z';
const record={employee_id:id(1),display_name:'Qasim Noor',work_date:day,status:'present',scheduled_work_minutes:420,worked_minutes:400,updated_at:version};

test('valid payload uses versions and does not invent worked time or zero-work holidays',()=>{
 assert.deepEqual(employeeAttendancePayload(people[0],{status:'present',scheduled:'420',worked:''},day),{
  employee_id:id(1),work_date:day,status:'present',scheduled_work_minutes:420,worked_minutes:null,updated_at:null});
 assert.throws(()=>employeeAttendancePayload(record,{status:'absent',scheduled:'420',worked:'15'},day),/worked minutes/i);
 assert.throws(()=>employeeAttendancePayload(record,{status:'holiday',scheduled:'60',worked:''},day),/holiday/i);
 assert.throws(()=>employeeAttendancePayload(record,{status:'present',scheduled:'1.5',worked:''},day),/whole/i);
 assert.deepEqual(employeeAttendancePayload(record,{status:'paid_leave',scheduled:'420',worked:''},day),{
  employee_id:id(1),work_date:day,status:'paid_leave',scheduled_work_minutes:420,worked_minutes:null,updated_at:version});
});

class N{
 constructor(tag,doc){this.tag=tag;this.ownerDocument=doc;this.nodes=[];this.events={};this.attrs={};this.textContent='';this.value='';this.disabled=false;this.hidden=false;}
 append(...nodes){this.nodes.push(...nodes);}
 replaceChildren(...nodes){this.nodes=nodes;}
 setAttribute(a,v){this.attrs[a]=v;}
 addEventListener(e,f){this.events[e]=f;}
 focus(){}
}
const doc={createElement(tag){return new N(tag,doc);}};
const all=n=>[n,...n.nodes.flatMap(all)];
const button=(root,txt)=>all(root).find(n=>n.tag==='button'&&n.textContent===txt);
const pick=(root,label)=>all(root).find(n=>n.tag==='select'&&n.attrs['aria-label']===label);
const input=(root,label)=>all(root).find(n=>n.tag==='input'&&n.attrs['aria-label']===label);
const tick=()=>new Promise(r=>setImmediate(r));
async function fixture({canWrite=true,live=()=>true,save=async args=>({...args,updated_at:version}),records=[record]}={}){
 const root=doc.createElement('main'),writes=[],reads=[];
 await mountEmployeeAttendance(root,{day,canWrite,current:live,call:async (action,args)=>{
  reads.push([action,args]);if(action==='roster')return people;if(action==='list')return records;
  writes.push(args);return save(args);
 }});
 return {root,writes,reads};
}
test('changes stay staged until save and paid leave preserves scheduled minutes',async()=>{
 const {root,writes}=await fixture();
 const selector=pick(root,'Attendance status for Qasim Noor');selector.value='paid_leave';selector.events.change();
 assert.equal(writes.length,0);
 await button(root,'Save attendance').events.click();await tick();
 assert.equal(writes.length,1);assert.equal(writes[0].scheduled_work_minutes,420);
 assert.equal(writes[0].worked_minutes,null);assert.equal(writes[0].updated_at,version);
});
test('read-only viewer gets records but no edit, bulk or save controls',async()=>{
 const {root,reads}=await fixture({canWrite:false});
 assert.ok(all(root).some(n=>n.textContent==='Qasim Noor'));
 assert.equal(pick(root,'Attendance status for Qasim Noor'),undefined);assert.equal(button(root,'Save attendance'),undefined);
 assert.deepEqual(reads.map(([read])=>read),['roster','list']);
});
test('date change asks before discarding edits',async()=>{
 const {root,reads}=await fixture();
 const selector=pick(root,'Attendance status for Qasim Noor');selector.value='absent';selector.events.change();
 input(root,'Attendance date').value='2026-12-16';
 await button(root,'Load date').events.click();
 assert.equal(reads.length,2);assert.ok(!button(root,'Discard changes and switch date').hidden);
 await button(root,'Discard changes and switch date').events.click();
 assert.ok(reads.some(([action,args])=>action==='list'&&args.starts_on==='2026-12-16'));
});
test('bulk stages only filtered marked entries and keeps failures pending',async()=>{
 const {root,writes}=await fixture({save:async()=>{throw Error('conflict');}});
 const query=input(root,'Search employees');
 query.value='qasim';query.events.input();
 const status=pick(root,'Bulk attendance status');status.value='holiday';
 button(root,'Apply to visible employees').events.click();
 assert.equal(writes.length,0);
 await button(root,'Save attendance').events.click();
 assert.equal(writes.length,1);assert.equal(writes[0].employee_id,id(1));
 assert.equal(writes[0].scheduled_work_minutes,0);
 assert.equal(button(root,'Save attendance').disabled,false);
 assert.ok(all(root).some(n=>n.textContent.includes('1 not saved')));
});
test('loads pages past the first 100 without truncating the staff roster',async()=>{
 const root=doc.createElement('main'),rows=Array.from({length:101},(_,i)=>({
  employee_id:id(i+1),display_name:'Employee '+(i+1),staff_role:'teacher'}));
 const offsets=[];
 await mountEmployeeAttendance(root,{day,canWrite:false,call:async(action,args)=>{
  if(action==='list')return [];
  offsets.push(args.offset);return rows.slice(args.offset,args.offset+args.limit);
 }});
 assert.deepEqual(offsets,[0,100]);
 assert.ok(all(root).some(n=>n.textContent==='Employee 101'));
});
test('scope change during a save stops subsequent employee writes',async()=>{
 let active=true,complete;
 const {root,writes}=await fixture({live:()=>active,save:args=>new Promise(resolve=>{complete=()=>resolve({...args,updated_at:version});})});
 for(const employee of people){
  const status=pick(root,'Attendance status for '+employee.display_name);
  status.value='holiday';status.events.change();
 }
 const saving=button(root,'Save attendance').events.click();
 await tick();assert.equal(writes.length,1);
 active=false;complete();await saving;
 assert.equal(writes.length,1);
});
