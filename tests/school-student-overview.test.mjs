import assert from 'node:assert/strict';
import test from 'node:test';
import {mountStudentOverview} from '../school-student-overview.mjs';
class N{constructor(tag){this.tag=tag;this.ownerDocument=doc;this.children=[];this.events={};}
append(...kids){this.children.push(...kids);}
replaceChildren(...kids){this.children=kids;}
setAttribute(){}addEventListener(key,fn){this.events[key]=fn;}}
const doc={createElement:tag=>new N(tag)};
const all=n=>[n,...n.children.flatMap(all)];
const find=(node,text)=>all(node).find(n=>n.textContent===text);
const sources={
 now:()=>Date.parse('2026-12-16T04:15:00Z'),
 loadToday:async()=>({time_zone:'Asia/Karachi',server_now:'2026-12-16T04:15:00Z',periods:[
 {subject_name:'Mathematics',begins_at:'2026-12-16T04:00:00Z',ends_at:'2026-12-16T04:30:00Z',room:'4'}]}),
 loadLearning:async()=>[{published:true,due_at:'2026-12-16T08:00:00Z',title:'Upcoming quiz',submission_type:'quiz'},
 {published:false,due_at:'2026-12-16T08:00:00Z',title:'Hidden draft'},{published:true,due_at:'2000-12-16T08:00:00Z',title:'Expired'}],
 loadResults:async()=>[{title:'Missed quiz',status:'not_attempted',marks:null,max_marks:5}],
 loadAttendance:async()=>({attendance_percent:0})
};
test('shows live school-local period, published upcoming work, missed result and genuine 0%',async()=>{
 const root=new N('main'),targets=[];
 await mountStudentOverview(root,{...sources,current:()=>true,go:target=>targets.push(target)});
 assert.ok(find(root,'09:00 – 09:30 · Room 4 · In progress'));
 assert.ok(find(root,'Upcoming quiz'));assert.ok(!find(root,'Hidden draft'));assert.ok(!find(root,'Expired'));
 assert.ok(find(root,'Fail · Not attempted'));assert.ok(!find(root,'0 / 5'));assert.ok(find(root,'0%'));
 find(root,'View my performance').events.click();assert.deepEqual(targets,['My performance']);
});
test('partial failure leaves the other cards available',async()=>{
 const root=new N('main');
 await mountStudentOverview(root,{...sources,current:()=>true,go(){},loadToday:async()=>{throw Error('Unavailable')}});
 assert.ok(find(root,'Retry today’s timetable'));assert.ok(find(root,'Upcoming quiz'));
});
test('a late response after navigating away cannot render student data',async()=>{
 const root=new N('main');let active=true,done;
 const loading=mountStudentOverview(root,{...sources,current:()=>active,go(){},loadLearning:()=>new Promise(resolve=>{done=resolve;})});
 active=false;done([{published:true,due_at:'2026-12-16T08:00:00Z',title:'Late work'}]);await loading;
 assert.ok(!find(root,'Late work'));
});
test('prioritizes the next lesson and shows attendance on a bounded meter',async()=>{
 const root=new N('main');
 await mountStudentOverview(root,{...sources,current:()=>true,go(){},loadToday:async()=>({time_zone:'Asia/Karachi',server_now:'2026-12-16T04:15:00Z',periods:[
 {subject_name:'Science',begins_at:'2026-12-16T06:00:00Z',ends_at:'2026-12-16T06:30:00Z'},
 {subject_name:'English',begins_at:'2026-12-16T05:00:00Z',ends_at:'2026-12-16T05:30:00Z'}]})});
 const labels=all(root).filter(n=>n.className==='student-overview-chip').map(n=>n.textContent);
 assert.deepEqual(labels,['Next lesson','Due today']);
 const meter=all(root).find(n=>n.tag==='meter');
 assert.equal(meter?.value,0);
 assert.equal(meter?.max,100);
});
test('shows only upcoming published work and papers within seven days',async()=>{
 const root=new N('main');
 await mountStudentOverview(root,{...sources,current:()=>true,go(){},
 loadLearning:async()=>[{title:'Too late',published:true,due_at:'2026-12-23T04:15:00Z'},{title:'Due within week',published:true,due_at:'2026-12-23T04:14:59Z'}],
 loadExams:async()=>[{name:'Midterm',time_zone:'Asia/Karachi',papers:[
  {subject:'Chemistry',schedule_published:true,scheduled_at:'2026-12-17T09:00:00Z'},
  {subject:'Hidden paper',schedule_published:false,scheduled_at:'2026-12-17T10:00:00Z'},
  {subject:'Later paper',schedule_published:true,scheduled_at:'2026-12-24T09:00:00Z'}
 ]}]});
 assert.ok(find(root,'Due within week'));assert.ok(!find(root,'Too late'));
 assert.ok(find(root,'Midterm · Chemistry'));assert.ok(!all(root).some(n=>n.textContent?.includes('Hidden paper')||n.textContent?.includes('Later paper')));
});
test('shows normalized marks oldest first, excludes missed scores, and shows recorded absence dates',async()=>{
 const root=new N('main');
 await mountStudentOverview(root,{...sources,current:()=>true,go(){},
 loadResults:async()=>[{title:'Newest',assessment_date:'2026-12-15',status:'pass',marks:9,max_marks:10},
  {title:'Older',assessment_date:'2026-12-07',status:'pass',marks:3,max_marks:5},
  {title:'Missed',assessment_date:'2026-12-10',status:'missed',marks:null,max_marks:10}],
 loadAttendance:async()=>({attendance_percent:75,present:2,late:1,absent:1,excused:1,unmarked:5,days:[
  {date:'2026-12-14',status:'absent'},{date:'2026-12-15',status:'unmarked'}]})});
 const trend=all(root).find(n=>n.innerHTML?.includes('Recent scores'));
 assert.match(trend.innerHTML,/Older.*60%.*Newest.*90%/s);assert.doesNotMatch(trend.innerHTML,/Missed/);
 assert.ok(find(root,'14 Dec'));assert.ok(!find(root,'15 Dec'));assert.ok(find(root,'75%'));
});

test('visual overview shows school-local agenda and routes hero shortcuts',async()=>{
 const root=new N('main'),targets=[];
 await mountStudentOverview(root,{...sources,current:()=>true,go:target=>targets.push(target)});
 assert.ok(find(root,'Your school day'));
 assert.ok(find(root,'In progress'));
 assert.ok(all(root).find(n=>n.tag==='link'&&n.href==='./school-student-overview-style.css?v=1'));
 const agenda=all(root).find(n=>n.className==='student-overview-hero-agenda');
 assert.ok(all(agenda).some(n=>n.textContent.includes('09:00 – 09:30')&&n.textContent.includes('Room 4')));
 find(root,'View timetable').events.click();find(root,'View learning').events.click();
 assert.deepEqual(targets,['Timetable','Learning']);
});

test('Overview shows one published average per exam and omits individual exam subjects',async()=>{
 const root=new N('main');
 await mountStudentOverview(root,{...sources,current:()=>true,go(){},
 loadResults:async()=>[
  {source:'exam',subject_name:'Hidden individual math mark',title:'Midterm',marks:80,max_marks:100,status:'pass',assessment_date:'2026-12-15'},
  {source:'physical',subject_name:'Science',title:'Lab quiz',marks:9,max_marks:10,status:'graded',assessment_date:'2026-12-14'}],
 loadExamAverages:async()=>[
  {name:'Midterm',average_percent:70,published_subjects:2,release_day:'2026-12-15'},
  {name:'Final',average_percent:55,published_subjects:1,release_day:'2026-12-13'}]});
 assert.equal(all(root).filter(n=>n.textContent==='Midterm').length,1);
 assert.ok(all(root).some(n=>n.textContent?.includes('70% average · 2 published subjects')));
 assert.ok(!all(root).some(n=>n.textContent?.includes('Hidden individual math mark')||n.textContent?.includes('80 / 100')));
 assert.ok(find(root,'Lab quiz'));assert.ok(find(root,'Final'));
});

test('upcoming events show only published future entries, sorted and linked to Calendar',async()=>{
 const root=new N('main'),routes=[];
 await mountStudentOverview(root,{...sources,current:()=>true,go:x=>routes.push(x),
  loadEvents:async()=>({timeZone:'Asia/Karachi',items:[
   {title:'Later fixture event',starts_at:'2026-12-17T08:00:00Z',ends_at:'2026-12-17T09:00:00Z',published:true},
   {title:'Draft fixture event',starts_at:'2026-12-16T08:00:00Z',ends_at:'2026-12-16T09:00:00Z',published:false},
   {title:'Past fixture event',starts_at:'2026-12-15T08:00:00Z',ends_at:'2026-12-15T09:00:00Z',published:true},
   {title:'Next fixture event',starts_at:'2026-12-16T08:00:00Z',ends_at:'2026-12-16T09:00:00Z',published:true}]})
 });
 const labels=all(root).map(n=>n.textContent);
 assert.ok(labels.indexOf('Next fixture event')<labels.indexOf('Later fixture event'));
 assert.ok(!labels.includes('Draft fixture event'));assert.ok(!labels.includes('Past fixture event'));
 assert.ok(labels.some(s=>s?.includes('13:00')&&s?.includes('School time')));
 find(root,'Open Calendar').events.click();assert.deepEqual(routes,['Calendar']);
});
