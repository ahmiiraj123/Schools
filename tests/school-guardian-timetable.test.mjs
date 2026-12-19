import {test} from 'node:test';
import assert from 'node:assert/strict';
import {guardianTimetableDayShift,guardianTimetableModel,mountGuardianTimetable} from '../school-guardian-timetable.mjs';
const first={id:'10000000-0000-0000-0000-000000000001',display_name:'First Child'};
const second={id:'10000000-0000-0000-0000-000000000002',display_name:'Second Child'};
const today='2026-12-19',tomorrow='2026-12-20';
const lesson=(name='English',date=today)=>({subject_name:name,class_name:'Grade 8 A',room:'A1',begins_at:date+'T10:00:00Z',ends_at:date+'T12:00:00Z'});
const payload=(date=today,periods=[lesson()])=>({date,today,min_date:'2026-11-19',max_date:'2027-01-18',time_zone:'UTC',server_now:today+'T11:00:00Z',rolling_active:true,periods});
const wait=()=>new Promise(resolve=>setImmediate(resolve));
class Fake{
 constructor(tag){this.tag=tag;this.children=[];this.listeners={};this.ownerDocument={createElement:t=>new Fake(t)};}
 append(...items){this.children.push(...items);}
 replaceChildren(...items){this.children=items;}
 setAttribute(){}
 focus(){}
 addEventListener(name,fn){this.listeners[name]=fn;}
}
const all=node=>[node,...node.children.flatMap(all)];
const named=(root,text)=>all(root).find(n=>n.textContent===text);
test('school date normalization uses valid ISO dates and only selected day periods',()=>{
 assert.equal(guardianTimetableDayShift('2026-02-28',1),'2026-03-01');
 assert.equal(guardianTimetableDayShift('2026-02-31',1),null);
 assert.deepEqual(guardianTimetableModel(payload(today,[lesson(),lesson('Future',tomorrow)])).periods.map(p=>p.subject),['English']);
 assert.throws(()=>guardianTimetableModel({...payload(),today:null}),/Invalid/);
});
test('one child opens timetable automatically and navigates with the school date',async()=>{
 const root=new Fake('main'),calls=[];
 const cleanup=await mountGuardianTimetable(root,{clock:()=>0,call:async (method,args)=>{
  calls.push([method,args]);
  if(method.endsWith('children'))return [first];
  return payload(args.p_day??today,[lesson('English',args.p_day??today)]);
 }});
 assert.equal(root.children[0].hidden,true);
 assert.ok(named(root,'In progress'));
 assert.ok(named(root,'Grade 8 A · Room A1'));
 named(root,'Next day').listeners.click();await wait();
 assert.ok(named(root,'Upcoming'));
 assert.deepEqual(calls[2],['schools_guardian_timetable_day',{p_student_id:first.id,p_day:tomorrow}]);
 cleanup();
});
test('child switch clears old rows while fetching and a revoked link clears the selector',async()=>{
 const root=new Fake('main'),calls=[];let resolve;
 const cleanup=await mountGuardianTimetable(root,{clock:()=>0,call:async (method,args)=>{
  calls.push([method,args]);
  if(method.endsWith('children'))return [first,second];
  if(args.p_student_id===first.id)return payload();
  return new Promise(r=>{resolve=r;});
 }});
 const header=root.children[0],select=header.children[0].children[0];
 select.value=second.id;select.listeners.change();
 assert.ok(!named(root,'English'));
 resolve(payload(today,[lesson('Science')]));await wait();
 assert.ok(named(root,'Science'));assert.ok(!named(root,'English'));
 cleanup();
 const revoked=new Fake('main');
 const stop=await mountGuardianTimetable(revoked,{call:async method=>{if(method.endsWith('children'))return [first,second];throw Object.assign(Error('private context'),{code:'42501'});}});
 assert.ok(named(revoked,'Refresh linked children'));
 assert.equal(revoked.children[0].hidden,true);
 assert.doesNotMatch(revoked.children[1].textContent,/private context/);
 stop();
});
test('Parent uses the Student schedule hero and agenda, with no teacher identity',async()=>{
 const root=new Fake('main');
 const cleanup=await mountGuardianTimetable(root,{clock:()=>0,call:async method=>method.endsWith('children')?[first]:
  payload(today,[{...lesson(),teacher_name:'Private staff name',staff_email:'private@example.test'}])});
 const byClass=cls=>all(root).find(n=>n.className?.split(' ').includes(cls));
 assert.ok(byClass('student-schedule-hero'));
 assert.ok(byClass('student-schedule-agenda'));
 assert.ok(byClass('student-schedule-day'));
 assert.ok(byClass('student-schedule-time'));
 assert.ok(byClass('student-schedule-meta'));
 assert.ok(named(root,'In progress'));
 assert.ok(!named(root,'Private staff name'));
 cleanup();
});
