import test from 'node:test';
import assert from 'node:assert/strict';
import {attendancePayrollMonth,attendancePayrollReady,mountAttendancePayrollReview} from '../school-attendance-payroll-review.mjs';
const employee='00000000-0000-4000-8000-000000000001',next='00000000-0000-4000-8000-000000000002';
const scope={month:'2026-11',currency:'GBP',employee_ids:[employee]};
const response={ready:true,...scope,starts_on:'2026-11-01',ends_on:'2026-11-30',preview_revision:'precise-server-token',lines:[{employee_id:employee,rate_minor:80000,gross_minor:80000,deductions_minor:10000,net_minor:70000,issues:[]}]};
test('closed month bounds are exact, including leap February',()=>{
 assert.deepEqual(attendancePayrollMonth('2024-02','2024-03'),{starts_on:'2024-02-01',ends_on:'2024-02-29',next_on:'2024-03-01'});
 assert.equal(attendancePayrollMonth('2026-12','2026-12'),null);assert.equal(attendancePayrollMonth('2026-13','2027-02'),null);
});
test('wrong dates, currency, roster, money or unresolved attendance cannot create drafts',()=>{
 assert.equal(attendancePayrollReady(response,scope,'2026-12'),true);
 for(const bad of [{currency:'USD'},{ends_on:'2026-12-01'},{ready:false},{existing_run_id:next},{issues:['month_not_closed']},{lines:[]},{lines:[{...response.lines[0],issues:['missing_attendance']}]},{lines:[{...response.lines[0],employee_id:next}]},{lines:[{...response.lines[0],net_minor:1}]}]){
  assert.equal(attendancePayrollReady({...response,...bad},scope,'2026-12'),false);
 }
});
class N{
 constructor(tag){this.tag=tag;this.textContent='';this.value='';this.kids=[];this.events={};}
 append(...n){this.kids.push(...n);} replaceChildren(...n){this.kids=n;} setAttribute(){} addEventListener(k,cb){this.events[k]=cb;}
 contains(n){return tree(this).includes(n);} querySelectorAll(sel){return tree(this).filter(n=>n.tag===sel);}
}
const tree=x=>[x,...x.kids.flatMap(tree)];
test('requires attestation, clears stale selection, and forwards only the reviewed draft inputs',async()=>{
 const doc={head:new N('head'),querySelector:()=>null,createElement:t=>new N(t)},root=new N('main'),built=[];
 root.ownerDocument=doc;await mountAttendancePayrollReview(root,{currency:'GBP',now:()=>new Date('2026-12-17T12:00Z'),
 loadRoster:async()=>[{employee_id:employee,display_name:'Staff A'}],preview:async()=>response,
 generate:async value=>{built.push(value);return {run_id:next,status:'draft'};}});
 const byText=(tag,text)=>tree(root).find(n=>n.tag===tag&&n.textContent===text);
 byText('button','Select all loaded staff').events.click();await byText('button','Preview payroll').events.click();
 const draft=byText('button','Create payroll draft');assert.equal(draft.disabled,true);await draft.events.click();assert.equal(built.length,0);
 const check=tree(root).find(n=>n.tag==='label'&&n.textContent.startsWith('I reviewed')).kids[0];check.checked=true;check.events.input();assert.equal(draft.disabled,false);
 byText('button','Clear selection').events.click();await draft.events.click();assert.equal(built.length,0);
 byText('button','Select all loaded staff').events.click();await byText('button','Preview payroll').events.click();check.checked=true;check.events.input();
 await byText('button','Create payroll draft').events.click();assert.deepEqual(built,[{...scope,preview_revision:'precise-server-token',review_full_month:true}]);
});
