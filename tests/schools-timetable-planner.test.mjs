
import assert from 'node:assert/strict';
import test from 'node:test';
import {bindTimetableSettingsSections,planSettingsMarkup,timetableDraftMarkup} from '../school-timetable-planner.mjs';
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
 assert.match(html,/Teacher assignments[\s\S]*Grade 8A[\s\S]*Maths[\s\S]*Ayesha/);
 assert.doesNotMatch(html,/data-qualification|<Physics>/);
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

test('settings switch one section at a time without dropping values or hiding validation errors',()=>{
 const ids=['hours','weekly','rooms','teachers'];
 const node=dataset=>({dataset,events:{},attributes:{},hidden:false,addEventListener(e,fn){this.events[e]=fn},setAttribute(k,v){this.attributes[k]=v}});
 const buttons=ids.map(settingsTab=>node({settingsTab})),panels=ids.map(settingsPanel=>node({settingsPanel})),save=node({});
 const form=node({});form.querySelector=()=>save;
 const root={querySelectorAll:q=>q==='[data-settings-tab]'?buttons:panels};
 const show=bindTimetableSettingsSections(root,form);
 const enteredValue={value:'08:15'};
 show('hours');buttons[1].events.click();assert.deepEqual(panels.filter(p=>!p.hidden).map(p=>p.dataset.settingsPanel),['weekly']);
 assert.equal(save.hidden,false);assert.equal(buttons[1].attributes['aria-pressed'],'true');
 buttons[2].events.click();assert.equal(save.hidden,true);
 buttons[3].events.click();assert.deepEqual(panels.filter(p=>!p.hidden).map(p=>p.dataset.settingsPanel),['teachers']);
 const details={open:false};
 form.events.invalid({target:{closest:q=>q==='details'?details:panels[1]}});
 assert.equal(details.open,true);assert.equal(panels[1].hidden,false);assert.equal(save.hidden,false);
 assert.equal(enteredValue.value,'08:15');
});
