import {attendanceMode,matchingLessons,lessonMark,mountSchoolsAttendance} from '../school-attendance.mjs';
import assert from 'node:assert/strict';
const fixture={school:'31000000-0000-0000-0000-000000000001',one:'31000000-0000-0000-0000-000000000002',two:'31000000-0000-0000-0000-000000000003',lesson:'31000000-0000-0000-0000-000000000004',subject:'31000000-0000-0000-0000-000000000005',student:'31000000-0000-0000-0000-000000000006',secondLesson:'31000000-0000-0000-0000-000000000007',science:'31000000-0000-0000-0000-000000000008',scienceLesson:'31000000-0000-0000-0000-000000000009'};
const source=[{id:fixture.lesson,class_id:fixture.one,class_name:'Year 7A',subject_id:fixture.subject,subject_name:'Maths',begins_at:'2026-12-16T09:00:00Z',ends_at:'2026-12-16T10:00:00Z'}];
source.push({...source[0],id:fixture.secondLesson,begins_at:'2026-12-16T10:00:00Z',ends_at:'2026-12-16T11:00:00Z'},
 {...source[0],id:fixture.scienceLesson,subject_id:fixture.science,subject_name:'Science'});
const data={summary:{total:125,present:80,absent:7,late:2,unmarked:36,excused:0},roster:[{student_id:fixture.student,display_name:'Fixture pupil',status:'unmarked'}],has_more:false};
const classes=[{id:fixture.one,name:'Year 7A',branch_name:'Test branch',summary:data.summary}];
const opt=()=>{};
const doc={createElement(tag){return {tag,ownerDocument:doc,kids:[],event:{},value:'',append(...items){this.kids.push(...items)},prepend(...items){this.kids.unshift(...items)},replaceChildren(...items){this.kids=items},setAttribute(){},addEventListener(e,f){this.event[e]=f;}}}};
function find(root,pred){if(pred(root))return root;for(const x of root.kids){const found=find(x,pred);if(found)return found}}
const tick=()=>new Promise(resolve=>setImmediate(resolve));
const test=async (roles,scheduled=source)=>{
 const root=doc.createElement('div'),calls=[];
 await mountSchoolsAttendance(root,{school:fixture.school,roles,records:async(table,_fields,opts)=>{calls.push([table,opts]);return table==='school_students'?[{id:fixture.student,display_name:'Fixture pupil'}]:[]},rpc:async(fn,args)=>{
  calls.push([fn,args]);switch(fn){
   case 'schools_attendance_lessons':return scheduled;
   case 'schools_attendance_lesson_workspace':return data;
   case 'schools_attendance_daily_workspace':return {...data,classes,roster:data.roster.map(r=>({...r,status:args.p_status||r.status}))};
   default:return fixture.student;
  }
 }});
 return {root,calls};
};
assert.deepEqual(attendanceMode(['teacher']),{daily:false,markDaily:false,lesson:true});
assert.deepEqual(attendanceMode(['owner']),{daily:true,markDaily:true,lesson:true});
assert.equal(matchingLessons(source,fixture.two).length,0);
assert.equal(lessonMark(fixture.school,fixture.lesson,fixture.student,'missing'),null);
const teacher=await test(['teacher']);
assert.deepEqual(teacher.calls.map(x=>x[0]),['schools_attendance_lessons']);
find(teacher.root,x=>x.className==='attendance-class-card').event.click();await tick();
assert.equal(find(teacher.root,x=>x.tag==='form'),undefined);
const subject=find(teacher.root,x=>x.tag==='button'&&x.textContent==='Maths');
assert.ok(find(teacher.root,x=>x.tag==='button'&&x.textContent==='Science'));
subject.event.click();await tick();
assert.ok(find(teacher.root,x=>x.textContent==='Maths attendance summary'));
assert.equal(teacher.calls.at(-1)[1].p_lesson_id,fixture.lesson);
assert.ok(!find(teacher.root,x=>x.textContent==='Science attendance summary'));
find(teacher.root,x=>x.tag==='button'&&x.textContent==='10:00–11:00 UTC').event.click();await tick();
assert.equal(teacher.calls.at(-1)[1].p_lesson_id,fixture.secondLesson);
const mark=find(teacher.root,x=>x.id==='attendance-mark-'+fixture.student);mark.value='present';
const form=find(teacher.root,x=>x.tag==='form');await form.event.submit({preventDefault:opt});
assert.equal(teacher.calls.some(r=>r[0]==='schools_attendance_daily_workspace'),false);
assert.deepEqual(teacher.calls.find(r=>r[0]==='schools_mark_lesson_attendance')[1],{p_school_id:fixture.school,p_lesson_id:fixture.secondLesson,p_student_id:fixture.student,p_status:'present'});
const owner=await test(['owner']);
assert.deepEqual(owner.calls.map(x=>x[0]),['schools_attendance_daily_workspace']);
assert.ok(find(owner.root,x=>x.textContent==='Overall daily attendance'));
assert.ok(find(owner.root,x=>x.textContent==='125'));
find(owner.root,x=>x.className==='attendance-class-card').event.click();await tick();
assert.ok(find(owner.root,x=>x.className==='attendance-student attendance-unmarked'));
const f=find(owner.root,x=>x.id==='attendance-status');f.value='absent';f.event.change();await tick();
assert.equal(owner.calls.at(-1)[1].p_status,'absent');assert.equal(owner.calls.at(-1)[1].p_class_id,fixture.one);
assert.ok(find(owner.root,x=>x.className==='attendance-student attendance-absent'));
find(owner.root,x=>x.id==='attendance-mark-'+fixture.student).value='late';
await find(owner.root,x=>x.tag==='form').event.submit({preventDefault:opt});
assert.ok(owner.calls.some(r=>r[0]==='schools_set_attendance'&&r[1].p_status==='late'));
find(owner.root,x=>x.tag==='button'&&x.textContent==='Subject attendance').event.click();await tick();
find(owner.root,x=>x.tag==='button'&&x.textContent==='Science').event.click();await tick();
assert.equal(owner.calls.at(-1)[1].p_lesson_id,fixture.scienceLesson);
assert.ok(find(owner.root,x=>x.textContent==='Science attendance summary'));
const empty=await test(['teacher'],[]);
assert.ok(find(empty.root,x=>x.textContent?.startsWith('No lessons are assigned to you')));
assert.equal(find(empty.root,x=>x.tag==='form'),undefined);
const parent=await test(['parent']);assert.equal(find(parent.root,x=>x.tag==='form'),undefined);
assert.deepEqual(parent.calls.map(x=>x[0]),['school_students','school_attendance']);
console.log('Attendance dashboards: exact totals, statuses, class drill-down, teacher lesson scope and read-only parent passed.');
