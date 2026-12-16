
import assert from 'node:assert/strict';
import test from 'node:test';
import {groupTimetable,timetableCsv,timetableMarkup,schoolTimeToIso,timetablePrintGrid} from '../school-timetable-review.mjs';
test('timetable uses numerical grade ordering, school dates and start times',()=>{
 const rows=[
  {class_id:'10',class_name:'Grade 10',begins_at:'2026-12-22T05:00Z',ends_at:'2026-12-22T05:45Z'},
  {class_id:'5',class_name:'Grade 5',subject_name:'Second',begins_at:'2026-12-21T05:00Z',ends_at:'2026-12-21T05:45Z'},
  {class_id:'5',class_name:'Grade 5',subject_name:'First',begins_at:'2026-12-21T04:00Z',ends_at:'2026-12-21T04:45Z'}];
 const grouped=groupTimetable(rows,'Asia/Karachi');
 assert.deepEqual(grouped.map(x=>x.name),['Grade 5','Grade 10']);
 assert.match(grouped[0].days[0].label,/Monday/);
 assert.deepEqual(grouped[0].days[0].periods.map(x=>x.starts),['09:00','10:00']);
 assert.match(timetableMarkup(rows,{zone:'Asia/Karachi',editable:true}),/Grade 5[\s\S]*Monday[\s\S]*First[\s\S]*Second[\s\S]*Grade 10/);
 assert.doesNotMatch(timetableMarkup(rows,{zone:'Asia/Karachi'}),/data-edit-period/);
});
test('safe CSV and school-time conversion',()=>{
 const rows=[{class_id:'c',class_name:'=formula',subject_name:'Maths',room:'<room>',weekday:1,starts:'09:00',ends:'10:00'}];
 assert.match(timetableCsv(rows,'UTC',true),/"'=formula"/);
 assert.match(timetableMarkup(rows,{pattern:true}),/&lt;room&gt;/);
 assert.equal(schoolTimeToIso('2026-12-21','09:00','Asia/Karachi'),'2026-12-21T04:00:00.000Z');
 assert.equal(schoolTimeToIso('2026-10-25','01:30','Europe/London'),null);
});

test('export compacts subjects and teachers into weekday cells, with calendar weeks separated',()=>{
 const rows=[
  {class_id:'ten',class_name:'Grade 10',subject_name:'Physics',teacher_name:'Alice',begins_at:'2026-12-21T11:00Z',ends_at:'2026-12-21T12:00Z'},
  {class_id:'one',class_name:'Grade 1',subject_name:'Maths',teacher_name:'Ayesha',begins_at:'2026-12-21T08:00Z',ends_at:'2026-12-21T09:00Z'},
  {class_id:'one',class_name:'Grade 1',subject_name:'English',teacher_name:'Bilal',begins_at:'2026-12-21T09:00Z',ends_at:'2026-12-21T10:00Z'},
  {class_id:'one',class_name:'Grade 1',subject_name:'Art',teacher_name:'Sara',begins_at:'2026-12-26T08:00Z',ends_at:'2026-12-26T09:00Z'},
  {class_id:'one',class_name:'Grade 1',subject_name:'Sports',teacher_name:'Asif',begins_at:'2026-12-28T08:00Z',ends_at:'2026-12-28T09:00Z'}];
 const pdf=timetablePrintGrid(rows,'Asia/Karachi');
 assert.match(pdf,/<th scope="col">Grade<\/th><th scope="col">Monday<\/th><th scope="col">Tuesday<\/th>/);
 assert.match(pdf,/Week starting 2026-12-21[\s\S]*Grade 1[\s\S]*Maths[\s\S]*Ayesha[\s\S]*English[\s\S]*Bilal[\s\S]*Grade 10[\s\S]*Week starting 2026-12-28[\s\S]*Sports/);
 assert.match(pdf,/<th scope="col">Saturday<\/th>/);
 assert.doesNotMatch(pdf,/<th scope="col">Sunday<\/th>/);
 const csv=timetableCsv(rows,'Asia/Karachi');
 assert.match(csv,/^"Grade","Monday","Tuesday","Wednesday","Thursday","Friday","Saturday","Week starting"/);
 assert.match(csv,/"13:00–14:00 Maths · Ayesha\n14:00–15:00 English · Bilal"/);
});

test('an inactive roll hides even stale returned periods and has no delete or export controls',async()=>{
 const root={
  innerHTML:'',nodes:{},
  querySelector(k){return this.nodes[k]??={innerHTML:'',textContent:'',replaceChildren(){this.innerHTML='';}};}
 };
 const {mountPublishedTimetable}=await import('../school-timetable-review.mjs');
 const clean=mountPublishedTimetable(root,{call:async()=>({rolling_active:false,slots:[{subject_name:'Stale maths'}]}),active:()=>true,label:'test',errorText:()=>''});
 await new Promise(resolve=>setImmediate(resolve));
 assert.match(root.nodes['[data-view-periods]'].innerHTML,/No active rolling timetable/);
 assert.doesNotMatch(root.nodes['[data-view-periods]'].innerHTML,/Stale maths/);
 assert.equal(root.nodes['[data-view-export]'].innerHTML,'');
 assert.doesNotMatch(root.innerHTML,/Delete timetable/);
 clean();
});
