
import assert from 'node:assert/strict';
import test from 'node:test';
import {roomSettingsMarkup,timetableDraftMarkup} from '../school-timetable-planner.mjs';
test('room controls preserve status, labels and safe text',()=>{
 const html=roomSettingsMarkup([{label:'<Lab>',available:true},{label:'Room 7',available:false}]);
 assert.match(html,/&lt;Lab&gt;[\s\S]*Mark unavailable/);
 assert.doesNotMatch(html,/<Lab>/);
 assert.match(html,/Room 7[\s\S]*Mark available/);
 assert.match(html,/does not remove existing periods/);
});
test('rolling pattern shows conflicts and unplaced weekly requirements separately',()=>{
 const html=timetableDraftMarkup({slots:[],already:1,missing:[{class_name:'Grade 8',subject_name:'Maths',count:1,reason:'Room unavailable'}],
 template_missing:[{class_name:'Grade 8',subject_name:'Science',count:2,reason:'No eligible teacher'}],time_zone:'UTC'});
 assert.match(html,/Room unavailable/);
 assert.match(html,/Not in the weekly repeating pattern/);
 assert.match(html,/No eligible teacher/);
});
