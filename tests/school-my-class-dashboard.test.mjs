import test from 'node:test';
import assert from 'node:assert/strict';
import {nextClassLesson,nextClassExam,homeworkToShow} from '../school-my-class-dashboard.mjs';
const now=Date.parse('2026-12-18T11:00:00Z');
const row=(class_name,subject,begins_at)=>({class_name,subject,begins_at,room:'Lab 2'});
test('only upcoming lessons belonging to the assigned class are surfaced',()=>{
 assert.equal(nextClassLesson({server_now:new Date(now).toISOString(),lessons:[row('Other','Ignore','2026-12-18T11:05:00Z'),row('8A','Past','2026-12-18T10:00:00Z'),row('8A','Maths','2026-12-18T12:00:00Z')]},'8A',now).subject,'Maths');
});
test('upcoming assessment only uses published schedules',()=>{
 assert.equal(nextClassExam([{name:'Midterm',papers:[{subject:'Draft',schedule_published:false,scheduled_at:'2026-12-18T11:01:00Z'},{subject:'English',schedule_published:true,scheduled_at:'2026-12-19T09:00:00Z'}]}],now).subject,'English');
});
test('submitted online items and quizzes are not pending homework; paper is separately labelled',()=>{
 const make=(id,submission_type)=>({id,title:id,submission_type,published:true,due_at:'2026-12-19T09:00:00Z'});
 const result=homeworkToShow([make('done','online'),make('quiz','quiz'),make('new','online'),make('paper','physical')],[{assignment_id:'done'}],now);
 assert.deepEqual(result.map(x=>[x.id,x.handIn]),[['new',false],['paper',true]]);
});
