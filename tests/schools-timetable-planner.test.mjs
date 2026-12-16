
import assert from 'node:assert/strict';
import test from 'node:test';
import {planSettingsMarkup,timetableDraftMarkup} from '../school-timetable-planner.mjs';
test('settings show class-specific teaching qualifications and one branch break',()=>{
 const d={plan:{time_zone:'Asia/Karachi',config:{days:[1,2],start:'08:45',end:'15:00',break_start:'10:00',break_end:'10:30',minutes:45,
  requirements:[{class_id:'eight',subject_id:'maths',periods:4}],qualifications:[{class_id:'eight',subject_id:'maths',teacher_user_id:'alice'}]}},
 classes:[{id:'eight',name:'Grade 8A',room_number:'R8'},{id:'nine',name:'Grade 9A',room_number:'R9'}],
 teachers:[{id:'alice',name:'Ayesha & Co.'},{id:'bilal',name:'Bilal'}],
 subjects:[{class_id:'eight',subject_id:'maths',subject_name:'Maths'},{class_id:'nine',subject_id:'physics',subject_name:'<Physics>'}]};
 const html=planSettingsMarkup(d);
 assert.match(html,/name="break_start" value="10:00"/);
 assert.match(html,/name="break_end" value="10:30"/);
 assert.match(html,/data-class="eight" data-subject="maths" value="4"/);
 assert.match(html,/data-teacher="alice" data-class="eight" data-subject="maths" checked/);
 assert.doesNotMatch(html,/data-teacher="alice" data-class="nine" data-subject="physics" checked|<Physics>/);
 assert.match(html,/Ayesha &amp; Co./);
});
test('draft displays current teacher, subject, time and remaining unplaced periods',()=>{
 const html=timetableDraftMarkup({time_zone:'Asia/Karachi',already:1,slots:[{begins_at:'2099-06-22T04:00:00Z',ends_at:'2099-06-22T04:45:00Z',class_name:'Grade 8A',subject_name:'Maths',teacher_name:'Ayesha',room:'r8'}],
  missing:[{count:2,class_name:'Grade 9A',subject_name:'Physics',reason:'No eligible active teacher'}]});
 assert.match(html,/1 proposed/);
 assert.match(html,/2 not placed/);
 assert.match(html,/Maths[\s\S]*Ayesha[\s\S]*9:00/);
 assert.match(html,/No eligible active teacher/);
 assert.match(html,/Nothing has been published/);
});
