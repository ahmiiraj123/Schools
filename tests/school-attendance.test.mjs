import {attendanceMode,matchingLessons,lessonMark,mountSchoolsAttendance} from '../school-attendance.mjs';

import assert from 'node:assert/strict';
const fixture={school:'31000000-0000-4000-8000-000000000001',one:'31000000-0000-4000-8000-000000000002',two:'31000000-0000-4000-8000-000000000003',lesson:'31000000-0000-4000-8000-000000000004',subject:'31000000-0000-4000-8000-000000000005',student:'31000000-0000-4000-8000-000000000006'};
const source=[{id:fixture.lesson,class_id:fixture.one,class_name:'Year 7A',subject_id:fixture.subject,subject_name:'Maths',begins_at:'2026-12-16T09:00:00Z',ends_at:'2026-12-16T10:00:00Z'}];
const opt=()=>{};
const doc={createElement(tag){return {tag,ownerDocument:doc,kids:[],event:{},value:'',append(...items){this.kids.push(...items)},prepend(...items){this.kids.unshift(...items)},replaceChildren(...items){this.kids=items},setAttribute(){},addEventListener(e,f){this.event[e]=f;}}}};
function find(root,pred){if(pred(root))return root;for(const x of root.kids){const found=find(x,pred);if(found)return found}}
const tick=()=>new Promise(resolve=>setImmediate(resolve));
const test=async roles=>{
 const root=doc.createElement('div'),calls=[];
 await mountSchoolsAttendance(root,{school:fixture.school,roles,records:async(table,_fields,opts)=>{calls.push([table,opts]);return table==='school_students'?[{id:fixture.student,display_name:'Fixture pupil'}]:[]},rpc:async(fn,args)=>{calls.push([fn,args]);switch(fn){
 case 'schools_attendance_lessons':return source;
 case 'schools_lesson_attendance':return [{student_id:fixture.student,display_name:'Fixture pupil',status:null}];
 default:return fixture.student;} }});
 return {root,calls};
};
assert.deepEqual(attendanceMode(['teacher']),{daily:false,markDaily:false,lesson:true});
assert.deepEqual(attendanceMode(['owner']),{daily:true,markDaily:true,lesson:true});
assert.equal(matchingLessons(source,fixture.two).length,0);
assert.equal(lessonMark(fixture.school,fixture.lesson,fixture.student,'missing'),null);
const teacher=await test(['teacher']);
assert.deepEqual(teacher.calls.map(x=>x[0]),['schools_attendance_lessons']);
const cls=find(teacher.root,x=>x.id==='attendance-class');
cls.value=fixture.one;cls.event.change();await tick();
const subject=find(teacher.root,x=>x.id==='attendance-subject');
subject.value=fixture.subject;subject.event.change();await tick();
const l=find(teacher.root,x=>x.id==='attendance-lesson');
l.value=fixture.lesson;l.event.change();await tick();
const mark=find(teacher.root,x=>x.id==='attendance-mark-'+fixture.student);mark.value='present';
const form=find(teacher.root,x=>x.tag==='form');await form.event.submit({preventDefault:opt});
assert.deepEqual(teacher.calls.map(x=>x[0]),['schools_attendance_lessons','schools_lesson_attendance','schools_mark_lesson_attendance']);
assert.deepEqual(teacher.calls[2][1],{p_school_id:fixture.school,p_lesson_id:fixture.lesson,p_student_id:fixture.student,p_status:'present'});
const owner=await test(['owner']);
assert.deepEqual(owner.calls.map(x=>x[0]),['school_students','school_attendance']);
find(owner.root,x=>x.id==='attendance-mark-'+fixture.student).value='late';
await find(owner.root,x=>x.tag==='form').event.submit({preventDefault:opt});
assert.equal(owner.calls.at(-1)[0],'schools_set_attendance');
const parent=await test(['parent']);assert.equal(find(parent.root,x=>x.tag==='form'),undefined);
console.log('Attendance: teacher filters and lesson RPC, owner daily RPC, parent read-only passed.');
