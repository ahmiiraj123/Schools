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
const doc={createElement(tag){return {tag,ownerDocument:doc,kids:[],event:{},value:'',attrs:{},showModal(){this.open=true;this.wasModal=true},close(){this.open=false;this.event.close?.()},focus(){this.focused=true},append(...items){this.kids.push(...items)},replaceChildren(...items){this.kids=items},setAttribute(k,v){this.attrs[k]=v},addEventListener(e,f){this.event[e]=f;}}}};
function find(root,pred){if(pred(root))return root;for(const x of root.kids){const found=find(x,pred);if(found)return found}}
const child=(root,txt)=>find(root,n=>n.textContent===txt);
const tick=()=>new Promise(resolve=>setImmediate(resolve));
async function fixture(roles,scheduled=periods,accessible=classes,publicationOverrides={},rosterOverride=null,scopeOptions={}){
 const {sliceRoster,statusPage,...scope}=scopeOptions;
 const root=doc.createElement('div'),calls=[];
 await mountSchoolsAttendance(root,{school,roles,branchId:branch,...scope,rpc:async(fn,args)=>{
  calls.push([fn,args]);switch(fn){
   case 'schools_attendance_subject_dashboard':return {classes:accessible,summary:data.summary};
   case 'schools_attendance_status_roster':return statusPage?statusPage(args):{roster:(rosterOverride??[]).slice(args.p_offset,args.p_offset+args.p_limit),has_more:(rosterOverride??[]).length>args.p_offset+args.p_limit};
   case 'schools_attendance_lessons':return scheduled;
   case 'schools_attendance_lesson_workspace':{
    const period=periods.find(item=>item.id===args.p_lesson_id)??periods[0];
    const start=Date.parse(period.begins_at);
    const full=(rosterOverride??data.roster).map(r=>({...r,status:args.p_status||r.status}));
    return {...data,roster:sliceRoster?full.slice(args.p_offset,args.p_offset+args.p_limit):full,has_more:sliceRoster&&full.length>args.p_offset+args.p_limit,publication:{
     status:'draft',phase:'ongoing',server_now:new Date(start+300000).toISOString(),starts_at:period.begins_at,ends_at:period.ends_at,
     can_mark:roles.includes('teacher'),can_publish:false,can_correct:false,remaining:1,...publicationOverrides
    }};
   }
   case 'schools_mark_lesson_attendance_bulk':return {saved_count:args.p_marks.length};
   case 'schools_publish_lesson_attendance':return {published:true,published_at:'2026-12-16T11:00:00Z'};
   case 'schools_correct_lesson_attendance':return {corrected:true};
   case 'schools_attendance_family_rollup':return {roster:data.roster,has_more:false};
   default:return student;
  }
 }});
 return {root,calls};
}
assert.deepEqual(attendanceMode(['teacher']),{admin:false,staff:true,teacher:true,corrector:false});
assert.deepEqual(attendanceMode(['owner']),{admin:true,staff:true,teacher:false,corrector:true});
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
const mark= find(teacher.root,x=>x.id==='attendance-mark-'+student);
assert.equal(child(teacher.root,'Save attendance').disabled,true);
child(teacher.root,'Absent all').event.click();assert.equal(mark.value,'absent');
mark.value='present';mark.event.change();
assert.equal(teacher.calls.some(r=>r[0].includes('mark_lesson_attendance')),false);
await find(teacher.root,x=>x.tag==='form'&&child(x,'Save attendance')).event.submit({preventDefault:opt});
assert.equal(teacher.calls.some(r=>r[0]==='schools_attendance_daily_workspace'||r[0]==='schools_set_attendance'),false);
assert.deepEqual(teacher.calls.find(r=>r[0]==='schools_mark_lesson_attendance_bulk')[1],{p_school_id:school,p_lesson_id:secondLesson,p_marks:[{student_id:student,status:'present'}]});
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
let returned=false;
const classOnly=await fixture(['owner'],periods,[...classes,{id:two,name:'Year 9A',summary:emptyStats,subjects:[]}],{},null,{initialClass:one,onReturnToClass:()=>{returned=true;}});
assert.ok(child(classOnly.root,'Year 7A attendance summary'));
assert.ok(!child(classOnly.root,'Year 9A')&&!child(classOnly.root,'Overall attendance')&&!child(classOnly.root,'Back to classes'));
child(classOnly.root,'Maths').event.click();await tick();
assert.equal(classOnly.calls.findLast(r=>r[0]==='schools_attendance_lessons')[1].p_class_id,one);
assert.ok(!find(classOnly.root,x=>x.id==='attendance-date'));
const callsBeforeHistory=classOnly.calls.length;
child(classOnly.root,'Load past attendance').event.click();
assert.equal(classOnly.calls.length,callsBeforeHistory);
assert.ok(child(classOnly.root,'Choose a past date, then load its attendance.'));
const scopedDate=find(classOnly.root,x=>x.id==='attendance-date');
const historyForm=find(classOnly.root,x=>x.className?.includes('attendance-history-form'));
const today=new Date().toISOString().slice(0,10), pastDay=new Date(Date.now()-86400000).toISOString().slice(0,10);
assert.equal(scopedDate.max,pastDay);
scopedDate.value=today;historyForm.event.submit({preventDefault:opt});await tick();
assert.equal(classOnly.calls.length,callsBeforeHistory);
scopedDate.value=pastDay;historyForm.event.submit({preventDefault:opt});await tick();
assert.equal(classOnly.calls.at(-1)[1].p_day,pastDay);
assert.ok(child(classOnly.root,'Year 7A attendance summary')&&!child(classOnly.root,'Year 9A'));
child(classOnly.root,'Back to today').event.click();await tick();
assert.equal(classOnly.calls.at(-1)[1].p_day,today);
assert.ok(!find(classOnly.root,x=>x.id==='attendance-date'));
assert.ok(child(classOnly.root,'Year 7A attendance summary')&&!child(classOnly.root,'Year 9A'));
child(classOnly.root,'Back to class').event.click();assert.equal(returned,true);
const unavailable=await fixture(['owner'],periods,[{id:two,name:'Year 9A',summary:emptyStats,subjects:[]}],{},null,{initialClass:one});
assert.ok(child(unavailable.root,'Attendance for this class is not available in the selected branch and date.'));
assert.ok(!child(unavailable.root,'Year 9A')&&!child(unavailable.root,'Overall attendance'));
const noLessons=await fixture(['teacher'],[],[]);
assert.ok(find(noLessons.root,x=>x.textContent?.startsWith('No lessons are assigned to you')));
const parent=await fixture(['parent']);assert.equal(find(parent.root,x=>x.tag==='form'),undefined);
assert.deepEqual(parent.calls.map(x=>x[0]),['schools_attendance_family_rollup']);
assert.ok(child(parent.root,'Attendance for this date'));
const lockedFixture=doc.createElement('div');
await mountSchoolsAttendance(lockedFixture,{school,roles:['teacher'],rpc:async(fn)=>{
 if(fn==='schools_attendance_subject_dashboard')return {classes,summary:data.summary};
 if(fn==='schools_attendance_lessons')return periods;
 if(fn==='schools_attendance_lesson_workspace')return {...data,roster:[{student_id:student,display_name:'Approved pupil',status:'excused',leave_locked:true}],publication:{status:'draft',phase:'ongoing',can_mark:true,server_now:'2026-12-16T09:15:00Z',remaining:0}};
 throw Error('Unexpected write');
}});
child(lockedFixture,'Year 7A').event.click();await tick();child(lockedFixture,'Maths').event.click();await tick();
assert.ok(child(lockedFixture,'Approved leave'));
assert.equal(find(lockedFixture,x=>x.className==='attendance-chip').textContent,'Excused');
assert.equal(find(lockedFixture,x=>x.tag==='form'),undefined);
console.log('One Attendance view: scope, summaries, actual period marks, no fabricated marks, and family read-only passed.');

async function drill(fixture){
 child(fixture.root,'Year 7A').event.click();await tick();child(fixture.root,'Maths').event.click();await tick();return fixture;
}
const early=await drill(await fixture(['teacher'],periods,classes,{status:'not_started',phase:'upcoming',server_now:'2026-12-16T08:55:00Z',remaining:1}));
assert.equal(child(early.root,'Save attendance'),undefined);
assert.equal(child(early.root,'Publish attendance'),undefined);
assert.ok(find(early.root,n=>n.textContent?.startsWith('Upcoming')));
const ended=await drill(await fixture(['teacher'],periods,classes,{phase:'ended',server_now:'2026-12-16T10:05:00Z',can_publish:true,remaining:0}));
assert.equal(child(ended.root,'Save attendance'),undefined);
assert.ok(child(ended.root,'Publish attendance'));
await find(ended.root,n=>n.tag==='form'&&child(n,'Publish attendance')).event.submit({preventDefault:opt});
assert.deepEqual(ended.calls.find(r=>r[0]==='schools_publish_lesson_attendance')[1],{p_school_id:school,p_lesson_id:lesson});
const closed=await drill(await fixture(['teacher'],periods,classes,{status:'published',phase:'ongoing',remaining:0,can_publish:true}));
assert.equal(child(closed.root,'Save attendance'),undefined);assert.equal(child(closed.root,'Publish attendance'),undefined);
const inherited=await drill(await fixture(['teacher'],periods,classes,{},[{student_id:student,display_name:'Legacy pupil',status:'present',mark_locked:true,legacy_locked:true}]));
assert.ok(child(inherited.root,'Existing mark locked'));assert.equal(child(inherited.root,'Save attendance'),undefined);
const admin=await drill(await fixture(['administrator'],periods,classes,{status:'published',phase:'ended',can_correct:true},[{student_id:student,display_name:'Fixture pupil',status:'excused',leave_locked:true,mark_locked:true}]));
assert.equal(child(admin.root,'Save attendance'),undefined);assert.ok(child(admin.root,'Make an audited correction'));
find(admin.root,n=>n.id==='attendance-correction-'+student).value='late';
const correction=find(admin.root,n=>n.tag==='form'&&child(n,'Save audited correction'));
await correction.event.submit({preventDefault:opt});assert.equal(admin.calls.some(r=>r[0]==='schools_correct_lesson_attendance'),false);
find(admin.root,n=>n.id==='attendance-reason-'+student).value='Verified the student arrived after the bell.';
await correction.event.submit({preventDefault:opt});
assert.deepEqual(admin.calls.find(r=>r[0]==='schools_correct_lesson_attendance')[1],{p_school_id:school,p_lesson_id:lesson,p_student_id:student,p_status:'late',p_reason:'Verified the student arrived after the bell.'});
const principal=await drill(await fixture(['principal'],periods,classes,{can_correct:true}));
assert.equal(child(principal.root,'Make an audited correction'),undefined);

const mixed=await drill(await fixture(['owner','teacher'],periods,classes,{can_mark:true,can_correct:true}));
assert.ok(child(mixed.root,'Save attendance'));assert.ok(child(mixed.root,'Make an audited correction'));
const otherTeacher=await drill(await fixture(['owner','teacher'],periods,classes,{can_mark:false,can_publish:false,can_correct:true}));
assert.equal(child(otherTeacher.root,'Save attendance'),undefined);assert.equal(child(otherTeacher.root,'Publish attendance'),undefined);

const roll=Array.from({length:56},(_,i)=>({student_id:id(200+i),display_name:'Pupil '+i,status:'unmarked',...(i===2?{status:'excused',leave_locked:true}:i===3?{status:'present',legacy_locked:true,mark_locked:true}:{})}));
const large=await drill(await fixture(['teacher'],periods,classes,{},roll,{sliceRoster:true}));
child(large.root,'Present all').event.click();
const first= find(large.root,x=>x.id==='attendance-mark-'+id(200));first.value='late';first.event.change();
await find(large.root,x=>x.tag==='form'&&child(x,'Save attendance')).event.submit({preventDefault:opt});
const batch=large.calls.find(r=>r[0]==='schools_mark_lesson_attendance_bulk')[1].p_marks;
assert.equal(batch.length,54);assert.equal(batch.find(m=>m.student_id===id(200)).status,'late');
assert.ok(batch.some(m=>m.student_id===id(255)&&m.status==='present'));
assert.ok(!batch.some(m=>[id(202),id(203)].includes(m.student_id)));

const statusRows=Array.from({length:51},(_,i)=>({student_id:id(1000+i),display_name:'Absent student '+(i+1),class_name:'Year 7A',branch_name:'Test branch',status:'absent'}));
{
 const {root,calls}=await fixture(['owner'],periods,classes,{},statusRows);
 const absent=child(root,'Absent');const tile=find(root,n=>n.tag==='button'&&n.kids.includes(absent));
 assert.ok(tile,'Admin absent tile is interactive');tile.event.click();await tick();
 const modal=find(root,n=>n.tag==='dialog'&&n.open);assert.ok(modal?.wasModal,'the roster is opened as a native modal');
 assert.ok(child(modal,'Absent students'));assert.ok(modal.attrs['aria-labelledby']);
 assert.ok(child(modal,'Absent student 1'));assert.ok(!child(modal,'Absent student 51'));
 child(root,'Show more students').event.click();await tick();
 assert.ok(child(root,'Absent student 1'));assert.ok(child(root,'Absent student 51'));
 const reads=calls.filter(([fn])=>fn==='schools_attendance_status_roster').map(([,x])=>x);
 assert.deepEqual(reads.map(x=>x.p_offset),[0,50]);assert.ok(reads.every(x=>x.p_branch_id===branch&&x.p_status==='absent'&&x.p_class_id===null&&x.p_day));
 child(modal,'Close').event.click();assert.equal(modal.open,false);assert.equal(tile.focused,true);assert.equal(tile.attrs['aria-expanded'],'false');
 assert.equal(reads.length,2);
 tile.event.click();await tick();modal.close();assert.equal(tile.attrs['aria-expanded'],'false');
}
{
 const {root,calls}=await fixture(['administrator'],periods,classes,{},statusRows,{initialClass:one});
 const tile=find(root,n=>n.tag==='button'&&n.kids?.some(k=>k.textContent==='Absent'));tile.event.click();await tick();
 assert.equal(calls.find(([fn])=>fn==='schools_attendance_status_roster')[1].p_class_id,one);
}
{
 const {root}=await fixture(['teacher']);
 assert.ok(!find(root,n=>n.tag==='button'&&n.kids?.some(k=>k.textContent==='Absent')));
}
const openAbsent=async root=>{find(root,n=>n.tag==='button'&&n.kids?.some(k=>k.textContent==='Absent')).event.click();return find(root,n=>n.tag==='dialog'&&n.open);};
{
 const downloads=[];
 const records=statusRows.map((r,i)=>i===0?{...r,display_name:'  =1+2',student_number:'A,"B"'}:r);
 const {root,calls}=await fixture(['owner'],periods,classes,{},records,{downloadRoster:(...args)=>downloads.push(args)});
 const modal=await openAbsent(root),download=child(modal,'Download list (PDF)');
 assert.ok(download.disabled,'download remains disabled until the first page confirms records');
 await tick();assert.equal(download.disabled,false);
 download.event.click();await tick();
 assert.equal(downloads.length,1);
 const [payload,fileName]=downloads[0];
 assert.equal(payload.rows.length,51);assert.equal(payload.rows[50].display_name,'Absent student 51');
 assert.equal(payload.rows[0].display_name,'  =1+2');
 assert.equal(payload.filterLabel,'Absent');assert.match(payload.day,/^\d{4}-\d{2}-\d{2}$/);
 assert.match(fileName,/^attendance-absent-.*\.pdf$/);
 assert.deepEqual(calls.filter(([rpc])=>rpc==='schools_attendance_status_roster').map(([,x])=>x.p_offset),[0,0,50]);
}
{
 const {root}=await fixture(['owner'],periods,classes,{},[],{downloadRoster:()=>assert.fail('Unexpected empty download')});
 const modal=await openAbsent(root);await tick();
 assert.ok(child(modal,'Download list (PDF)').disabled);
}
for(const cancel of [false,true]){
 let current=true,downloads=0,finish;
 const {root}=await fixture(['owner'],periods,classes,{},null,{live:()=>current,downloadRoster:()=>downloads++,
  statusPage:({p_offset})=>p_offset===0?{roster:statusRows.slice(0,50),has_more:true}:cancel?
   new Promise(resolve=>{finish=()=>resolve({roster:statusRows.slice(50),has_more:false});}):Promise.reject(Error('Unavailable'))});
 const modal=await openAbsent(root);await tick();child(modal,'Download list (PDF)').event.click();await tick();
 if(cancel){current=false;finish();}
 await tick();assert.equal(downloads,0);
 if(!cancel)assert.ok(child(modal,'The list could not be downloaded. Try again.'));
}
{
 const lateEditable=await drill(await fixture(['teacher'],periods,classes,{
  phase:'ended',server_now:'2026-12-16T10:05:00Z',lock_at:'2026-12-18T10:00:00Z',can_mark:true
 }));
 assert.ok(child(lateEditable.root,'Save attendance'));
 const atDeadline=await drill(await fixture(['teacher'],periods,classes,{
  phase:'ended',server_now:'2026-12-18T10:00:00Z',lock_at:'2026-12-18T10:00:00Z',can_mark:true
 }));
 assert.equal(child(atDeadline.root,'Save attendance'),undefined);
 const sealed=await drill(await fixture(['teacher'],periods,classes,{
  status:'published',phase:'ended',server_now:'2026-12-16T10:05:00Z',lock_at:'2026-12-18T10:00:00Z',can_mark:true
 }));
 assert.equal(child(sealed.root,'Save attendance'),undefined);
}
