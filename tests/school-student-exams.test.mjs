import {test} from 'node:test';
import assert from 'node:assert/strict';
import {partitionStudentExams,loadStudentExamSchedules,studentResultMarkup} from '../school-student-exams.mjs';
const paper=(date,published=false)=>({scheduled_at:date,published,subject:'English',result_date:published?'2026-12-17T10:00Z':null});
const date=d=>'2026-12-'+d+'T10:00Z';
const exam=(id,...papers)=>({id,name:id,class_name:'Grade 8',time_zone:'Europe/London',papers});
test('student phases are exclusive, ongoing is the local paper window, and complete release overrides dates',()=>{
 const rows=[exam('upcoming',paper(date('20'))),exam('partial',paper(date('17'),true),paper(date('20'))),
  exam('released',paper(date('20'),true)),exam('old',paper(date('01'))),exam('today',paper(date('18')))];
 const lists=partitionStudentExams(rows,[],new Date(date('18')));
 assert.deepEqual(lists.ongoing.map(x=>x.id),['partial','today']);
 assert.deepEqual(lists.upcoming.map(x=>x.id),['upcoming']);
 assert.deepEqual(lists.past.map(x=>x.id),['released','old']);
});
test('merge separate feeds without duplicating groups or injecting result-only papers into upcoming dates',async()=>{
 const p=paper(date('17'),true), row=exam('a',p);
 const reads=[]; const read=async(feed,limit,offset)=>{reads.push([feed,offset]);return offset?[]:Array.from({length:feed==='history'?51:1},(_,i)=>i===0?row:exam('other'+i,p));};
 const out=await loadStudentExamSchedules(read,new Date(date('18')));
 assert.equal(out.past.length,51);
 assert.ok(reads.some(([feed,offset])=>feed==='history'&&offset===51));
});
test('latest result presents one row per released subject and never prints thresholds',()=>{
 const markup=studentResultMarkup(exam('<b>Midterm</b>'),{rows:[{subject:'English',score:70,remark:'Pass'},{subject:'Maths',score:0,remark:'Fail'}]});
 assert.match(markup,/&lt;b&gt;Midterm/);
 assert.match(markup,/70%/);assert.match(markup,/0%/);assert.match(markup,/Download result card/);assert.doesNotMatch(markup,/threshold|passing percentage/i);
});
test('student entry point shows Recent only once and Latest has all own released subjects, not draft or repeated past results',async()=>{
 const {mountSchoolExams}=await import('../school-exams.mjs');
 const children=new Map(), marks=[];
 const root={classList:{add(){}},querySelector(k){if(!children.has(k))children.set(k,{innerHTML:'',querySelector:()=>null});return children.get(k);},
  addEventListener(type,callback){this[type]=callback;}};
 const recent=exam('Midterm', {...paper(date('17'),true),id:'p',subject:'English'}, {...paper(date('17'),true),id:'q',subject:'Maths'});
 const old=exam('Summer', {...paper(date('01'),true),id:'x',subject:'Science'});
 const recentFeed={...recent,passing_percentage:60,papers:[...recent.papers,{...paper(date('18'),false),id:'draft',subject:'Private draft'}]};
 await mountSchoolExams(root,{active:()=>true,student:true,
  read:async (feed,limit,offset)=>(feed==='history'?[recent,old]:[recentFeed,old]).slice(offset,offset+limit),
  loadMarks:async id=>{marks.push(id);return [{student_id:'own',student_name:'My Name',score_percent:id==='p'?62:58}];},errorText:String});
 const click=(examAction,id)=>root.click({target:{closest:()=>({dataset:{examAction,id}})}});
 const html=()=>children.get('[data-exam-list]').innerHTML;
 assert.match(children.get('[data-exam-views]').innerHTML,/Ongoing.*Upcoming.*Past exams/);
 await click('view','student-past');assert.match(html(),/Recent/);assert.equal((html().match(/<h3>Midterm<\/h3>/g)||[]).length,1);assert.match(html(),/Summer/);
 await click('panel','results');
 assert.match(html(),/English.*62%.*Pass/);assert.match(html(),/Maths.*58%.*Fail/);
 assert.doesNotMatch(html(),/Private draft|Passing percentage/);assert.deepEqual(marks,['p','q']);
 await click('view','past-results');assert.match(html(),/Summer/);assert.doesNotMatch(html(),/Midterm/);
});
