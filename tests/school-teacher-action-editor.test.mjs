import test from 'node:test';
import assert from 'node:assert/strict';
import {normalizeTeacherActions} from '../school-teacher-action-editor.mjs';
test('only valid registered action metadata reaches the owner; new keys appear without frontend changes',()=>{
 const a={key:'create_paper',label:'Create Paper',description:'Own drafts only',allowed:false};
 const b={key:'future_group',label:'Future school action',description:'New capability',allowed:true};
 assert.deepEqual(normalizeTeacherActions({actions:[a,b]}),[a,b]);
 assert.equal(normalizeTeacherActions({actions:[a,a]}),null);
 assert.equal(normalizeTeacherActions({actions:[{...a,allowed:'yes'}]}),null);
 assert.equal(normalizeTeacherActions({actions:[{...a,key:'__proto__'}]}),null);
 assert.deepEqual(normalizeTeacherActions({actions:[]}),[]);
});
test('teacher correction UI requires a permitted marked pupil, protects leave and imported records',async()=>{
 const {teacherCorrectionRow}=await import('../school-attendance.mjs');
 const pupil={student_id:'00000000-0000-4000-8000-000000000001',status:'present'};
 assert.equal(teacherCorrectionRow(pupil,{allowed:true,published:true}),true);
 assert.equal(teacherCorrectionRow({...pupil,draft:true},{allowed:true}),true);
 assert.equal(teacherCorrectionRow(pupil,{allowed:true}),false);
 assert.equal(teacherCorrectionRow(pupil,{allowed:false,published:true}),false);
 for(const block of [{leave_locked:true},{legacy_locked:true},{status:'unmarked'}])
   assert.equal(teacherCorrectionRow({...pupil,...block},{allowed:true,published:true}),false);
});
