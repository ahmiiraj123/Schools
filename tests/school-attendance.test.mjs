import {attendanceMode,matchingLessons,lessonMark,mountSchoolsAttendance} from '../school-attendance.mjs';
import assert from 'node:assert/strict';
const id=n=>'31000000-0000-0000-0000-'+String(n).padStart(12,'0');
const [school,one,two,lesson,maths,student,secondLesson,science,scienceLesson,emptySubject,branch]=Array.from({length:11},(_,i)=>id(i+1));
const periods=[{id:lesson,class_id:one,subject_id:maths,begins_at:'2026-12-16T09:00:00Z',ends_at:'2026-12-16T10:00:00Z'}];
periods.push({...periods[0],id:secondLesson,begins_at:'2026-12-16T10:00:00Z',ends_at:'2026-12-16T11:00:00Z'}, {...periods[0],id:scienceLesson,subject_id:science});
const emptyStats={total:1,present:0,absent:0,late:0,unmarked:1,excused:0};
const data={summary:{total:125,present:80,absent:7,late:2,unmarked:36,excused:0},roster:[{student_id:student,display_name:'Fixture pupil',status:'unmarked'}],has_more:false};
const classes=[{id:one,name:'Year 7A',branch_name:'Test branch',summary:data.summary,subjects:[{id:maths,name:'Maths',summary:data.summary},{id:science,name:'Science',summary:data.summary},{id:emptySubject,name:'French',summary:emptyStats}]}];
const opt=()=>{};
const doc={createElement(tag){return {tag,ownerDocument:doc,kids:[],event:{},value:'',append(...items){this.kids.push(...items)},replaceChildren(...items){this.kids=items},setAttribute(){},addEventListener(e,f){this.event[e]=f;}}}};
function find(root,pred){if(pred(root))return root;for(const x of root.kids){const found=find(x,pred);if(found)return found}}
const child=(root,txt)=>find(root,n=>n.textContent===txt);
const tick=()=>new Promise(resolve=>setImmediate(resolve));
async function fixture(roles,scheduled=periods,accessible=classes){
 const root=doc.createElement('div'),calls=[];
 await mountSchoolsAttendance(root,{school,roles,branchId:branch,rpc:async(fn,args)=>{
  calls.push([fn,args]);switch(fn){
   case 'schools_attendance_subject_dashboard':return {classes:accessible,summary:data.summary};
   case 'schools_attendance_lessons':return scheduled;
   case 'schools_attendance_lesson_workspace':return {...data,roster:data.roster.map(r=>({...r,status:args.p_status||r.status}))};
   case 'schools_attendance_family_rollup':return {roster:data.roster,has_more:false};
   default:return student;
  }
 }});
 return {root,calls};
}
assert.deepEqual(attendanceMode(['teacher']),{admin:false,staff:true});
assert.deepEqual(attendanceMode(['owner']),{admin:true,staff:true});
assert.equal(matchingLessons(periods,two).length,0);
assert.equal(lessonMark(school,lesson,student,'missing'),null);
const teacher=await fixture(['teacher']);
assert.deepEqual(teacher.calls.map(x=>x[0]),['schools_attendance_subject_dashboard']);
assert.equal(teacher.calls[0][1].p_branch_id,branch);
assert.ok(child(teacher.root,'Overall attendance'));assert.ok(child(teacher.root,'125'));
assert.equal(find(teacher.root,x=>x.id==='attendance-type'),undefined);
child(teacher.root,'Year 7A').event.click();await tick();
assert.ok(child(teacher.root,'Year 7A attendance summary'));assert.ok(child(teacher.root,'Science'));
assert.equal(find(teacher.root,x=>x.tag==='form'),undefined);
child(teacher.root,'Maths').event.click();await tick();
assert.ok(child(teacher.root,'Maths attendance summary'));
assert.deepEqual(teacher.calls.find(x=>x[0]==='schools_attendance_lessons')[1],{
 p_school_id:school,p_day:teacher.calls[0][1].p_day,p_class_id:one,p_subject_id:maths,p_branch_id:branch
});
assert.equal(teacher.calls.at(-1)[1].p_lesson_id,lesson);
child(teacher.root,'10:00–11:00 UTC').event.click();await tick();
assert.equal(teacher.calls.at(-1)[1].p_lesson_id,secondLesson);
find(teacher.root,x=>x.id==='attendance-mark-'+student).value='present';
await find(teacher.root,x=>x.tag==='form').event.submit({preventDefault:opt});
assert.equal(teacher.calls.some(r=>r[0]==='schools_attendance_daily_workspace'||r[0]==='schools_set_attendance'),false);
assert.deepEqual(teacher.calls.find(r=>r[0]==='schools_mark_lesson_attendance')[1],{p_school_id:school,p_lesson_id:secondLesson,p_student_id:student,p_status:'present'});
assert.equal(teacher.calls.filter(r=>r[0]==='schools_attendance_subject_dashboard').length,2);
const owner=await fixture(['owner'],periods,[...classes,{id:two,name:'Year 9A',summary:emptyStats,subjects:[]}]);
assert.ok(child(owner.root,'Year 9A'));assert.equal(find(owner.root,x=>x.id==='attendance-type'),undefined);
child(owner.root,'Year 9A').event.click();await tick();
assert.ok(child(owner.root,'Year 9A attendance summary'));assert.ok(child(owner.root,'No subjects or scheduled periods are available for this class on this date.'));
child(owner.root,'Back to classes').event.click();await tick();
child(owner.root,'Year 7A').event.click();await tick();child(owner.root,'French').event.click();await tick();
assert.ok(child(owner.root,'French attendance summary'));
assert.ok(child(owner.root,'No scheduled periods for this subject and date. Check the timetable before marking attendance.'));
assert.equal(find(owner.root,x=>x.tag==='form'),undefined);
child(owner.root,'Back to subjects').event.click();await tick();child(owner.root,'Science').event.click();await tick();
const status=find(owner.root,x=>x.id==='attendance-status');status.value='absent';status.event.change();await tick();
assert.equal(owner.calls.at(-1)[1].p_status,'absent');assert.equal(owner.calls.at(-1)[1].p_lesson_id,scienceLesson);
assert.equal(find(owner.root,x=>x.tag==='form'),undefined);
const noLessons=await fixture(['teacher'],[],[]);
assert.ok(find(noLessons.root,x=>x.textContent?.startsWith('No lessons are assigned to you')));
const parent=await fixture(['parent']);assert.equal(find(parent.root,x=>x.tag==='form'),undefined);
assert.deepEqual(parent.calls.map(x=>x[0]),['schools_attendance_family_rollup']);
assert.ok(child(parent.root,'Attendance for this date'));
const lockedFixture=doc.createElement('div');
await mountSchoolsAttendance(lockedFixture,{school,roles:['teacher'],rpc:async(fn)=>{
 if(fn==='schools_attendance_subject_dashboard')return {classes,summary:data.summary};
 if(fn==='schools_attendance_lessons')return periods;
 if(fn==='schools_attendance_lesson_workspace')return {...data,roster:[{student_id:student,display_name:'Approved pupil',status:'excused',leave_locked:true}]};
 throw Error('Unexpected write');
}});
child(lockedFixture,'Year 7A').event.click();await tick();child(lockedFixture,'Maths').event.click();await tick();
assert.ok(child(lockedFixture,'Approved leave'));
assert.equal(find(lockedFixture,x=>x.className==='attendance-chip').textContent,'Excused');
assert.equal(find(lockedFixture,x=>x.tag==='form'),undefined);
console.log('One Attendance view: scope, summaries, actual period marks, no fabricated marks, and family read-only passed.');
