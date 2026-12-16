
import assert from 'node:assert/strict';
import test from 'node:test';
import {groupTimetable,timetableCsv,timetableMarkup,schoolTimeToIso} from '../school-timetable-review.mjs';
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
 const rows=[{class_id:'c',class_name:'Grade 5',subject_name:'=formula',room:'<room>',weekday:1,starts:'09:00',ends:'10:00'}];
 assert.match(timetableCsv(rows,'UTC',true),/"'=formula"/);
 assert.match(timetableMarkup(rows,{pattern:true}),/&lt;room&gt;/);
 assert.equal(schoolTimeToIso('2026-12-21','09:00','Asia/Karachi'),'2026-12-21T04:00:00.000Z');
 assert.equal(schoolTimeToIso('2026-10-25','01:30','Europe/London'),null);
});
