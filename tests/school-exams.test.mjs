import test from 'node:test';
import assert from 'node:assert/strict';
import {examListMarkup} from '../school-exams.mjs';
test('list shows a single class exam for multiple papers and escapes labels',()=>{
 const markup=examListMarkup([{id:'g',name:'<Midterm>',class_name:'Grade 8 A',papers:[{subject:'Maths'},{subject:'English'}]}]);
 assert.equal((markup.match(/Open exam/g)||[]).length,1);
 assert.match(markup,/&lt;Midterm&gt;/);
 assert.match(markup,/Grade 8 A · 2 subjects/);
 assert.doesNotMatch(markup,/<Midterm>/);
 assert.match(examListMarkup([]),/No exams to show/);
});
test('only the first results page highlights its newest result, and dates have their own entry point',()=>{
 const entries=[{id:'first',name:'Final',papers:[{}]},{id:'second',name:'Midterm',papers:[{}]}];
 assert.equal((examListMarkup(entries,{view:'results'}).match(/Latest result/g)||[]).length,1);
 assert.doesNotMatch(examListMarkup(entries,{view:'results',firstPage:false}),/Latest result/);
 const upcoming=examListMarkup([{...entries[0],phase:'ongoing'}],{view:'upcoming'});
 assert.match(upcoming,/Ongoing/);
 assert.match(upcoming,/View dates/);
 assert.doesNotMatch(upcoming,/View results/);
});

test('navigation has exactly two top sections and keeps approval inside Results',async()=>{
 const {examNavigationMarkup}=await import('../school-exams.mjs');
 const exam=examNavigationMarkup({panel:'exams',view:'latest',editable:true,owner:true});
 assert.deepEqual([...exam.primary.matchAll(/data-id="([^"]+)"/g)].map(x=>x[1]),['exams','results']);
 assert.match(exam.secondary,/Latest exam/);assert.match(exam.secondary,/Upcoming &amp; ongoing/);
 assert.doesNotMatch(exam.secondary,/Waiting approval/);
 const results=examNavigationMarkup({panel:'results',view:'review',editable:true,owner:true});
 assert.match(results.secondary,/Waiting approval/);assert.match(results.secondary,/Enter &amp; publish/);
 assert.doesNotMatch(examNavigationMarkup({panel:'results',view:'published'}).secondary,/Waiting approval|Enter &amp; publish/);
});
test('correction only includes changed visible marks and ignores blank fields',async()=>{
 const {examCorrectionChanges}=await import('../school-exams.mjs');
 const marks=[{student_id:'s1',score_percent:65},{student_id:'s2',score_percent:80},{student_id:'s3',score_percent:10}];
 assert.deepEqual(examCorrectionChanges({'score-s1':'65.00','score-s2':'0','score-s3':'','score-foreign':'40'},marks),[{student_id:'s2',score_percent:0}]);
 assert.equal(examCorrectionChanges({'score-s1':'100.01'},marks),null);
});
test('owner opens reason and score changes from the Results approval queue',async()=>{
 const {mountSchoolExams}=await import('../school-exams.mjs');
 const history=[], children=new Map(), paper={innerHTML:'',querySelectorAll:()=>[]};
 const root={classList:{add(){}},querySelector(k){
  if(!children.has(k))children.set(k,{innerHTML:'',querySelector:q=>q==='[data-exam-paper]'?paper:null});
  return children.get(k);
 },addEventListener(type,callback){this[type]=callback;}};
 const exam={id:'g',name:'Midterm',class_name:'8A',papers:[{id:'p',subject:'Maths',published:true,correction_state:'pending'}]};
 await mountSchoolExams(root,{active:()=>true,editable:true,teacher:false,owner:true,
  read:async view=>{history.push(view);return [exam];},loadMarks:async()=>[{student_id:'s',student_name:'Pupil',score_percent:70}],
  correction:async (id,action)=>{history.push(id+':'+action);return {id:'r',reason:'Verified marking error',changes:[{student_name:'Pupil',previous_score_percent:70,score_percent:74}]};},
  errorText:e=>String(e)});
 const click=(examAction,id)=>root.click({target:{closest:()=>({dataset:{examAction,id}})}});
 await click('open','g');
 assert.doesNotMatch(children.get('[data-exam-list]').innerHTML,/data-exam-action="paper"/);
 await click('panel','results');await click('view','review');await click('open','g');await click('paper','p');
 assert.deepEqual(history,['latest','results','review','p:read']);
 assert.match(paper.innerHTML,/Verified marking error/);
 assert.match(paper.innerHTML,/70% → 74%/);
 assert.match(paper.innerHTML,/Approve &amp; publish correction/);
 assert.doesNotMatch(paper.innerHTML,/name="score-s"/);
});

test('latest panels take one record; past pages exclude it without hiding the second record',async()=>{
 const {examFeedPage,examNavigationMarkup}=await import('../school-exams.mjs');
 assert.deepEqual(examFeedPage('latest',true,0),{feed:'latest',limit:1,offset:0});
 assert.deepEqual(examFeedPage('past-exams',true,0),{feed:'latest',limit:31,offset:1});
 assert.deepEqual(examFeedPage('past-exams',false,30),{feed:'history',limit:31,offset:31});
 assert.deepEqual(examFeedPage('latest',false,0),{feed:'history',limit:1,offset:0});
 assert.deepEqual(examFeedPage('latest-result',false,0),{feed:'results',limit:1,offset:0});
 assert.deepEqual(examFeedPage('past-results',false,0),{feed:'results',limit:31,offset:1});
 assert.doesNotMatch(examListMarkup([{id:'g',name:'An older result',papers:[{}]}],{view:'past-results'}),/Latest result/);
 assert.match(examNavigationMarkup({panel:'exams',view:'latest'}).secondary,/Latest exam.*Past exams.*Upcoming/);
 assert.match(examNavigationMarkup({panel:'results',view:'latest-result'}).secondary,/Latest result.*Past results/);
});

test('only subject results already published are labelled Result released',async()=>{
 const {mountSchoolExams}=await import('../school-exams.mjs');
 const children=new Map();
 const root={classList:{add(){}},querySelector(k){
  if(!children.has(k))children.set(k,{innerHTML:'',querySelector:()=>null});
  return children.get(k);
 },addEventListener(type,callback){this[type]=callback;}};
 const exam={id:'g',name:'Midterm',class_name:'8A',papers:[
  {id:'p',subject:'Maths',published:true,schedule_published:true},
  {id:'q',subject:'English',published:false,schedule_published:true,review_state:'pending'},
  {id:'r',subject:'Science',published:true,schedule_published:true,correction_state:'pending'}]};
 await mountSchoolExams(root,{active:()=>true,editable:false,teacher:true,owner:false,read:async()=>[exam],errorText:String});
 const click=(examAction,id)=>root.click({target:{closest:()=>({dataset:{examAction,id}})}});
 const rows=()=>[...children.get('[data-exam-list]').innerHTML.matchAll(/<tr><td[\s\S]*?<\/tr>/g)].map(m=>m[0]);
 await click('open','g');
 assert.match(rows()[0],/Maths<\/strong>.*Result released/);
 assert.match(rows()[1],/English.*Published/);
 assert.doesNotMatch(rows()[1],/Result released/);
 assert.match(rows()[2],/Science<\/strong>.*Result released/);
 await click('panel','results');await click('view','work');await click('open','g');
 assert.equal((rows()[0].match(/Result released/g)||[]).length,1);
 assert.match(rows()[1],/Awaiting owner approval/);
 assert.doesNotMatch(rows()[1],/Result released/);
 assert.match(rows()[2],/Result released.*Correction waiting approval/);
});

test('exam remarks use the exact saved threshold and do not grade missing values',async()=>{
 const {examResultRemark}=await import('../school-exams.mjs');
 assert.equal(examResultRemark(49.99,50),'Fail');
 assert.equal(examResultRemark(50,50),'Pass');
 assert.equal(examResultRemark(90,50),'Pass');
 assert.equal(examResultRemark('49.99','50.00'),'Fail');
 assert.equal(examResultRemark(0,0),'Pass');
 assert.equal(examResultRemark(null,50),'Not graded');
 assert.equal(examResultRemark(52,null),'Not set');
});

test('result card lists only visible published papers and keeps separate pupils with identical names',async()=>{
 const {examReportCards,examListMarkup}=await import('../school-exams.mjs');
 const exam={id:'g',name:'Midterm',class_name:'8A',passing_percentage:60,papers:[
  {id:'p',subject:'Maths',published:true},{id:'q',subject:'English',published:false},{id:'r',subject:'Science',published:true}]};
 const calls=[];
 const cards=await examReportCards(exam,async id=>{
  calls.push(id);
  return id==='p'?[{student_id:'a',student_name:'Alex',score_percent:60},{student_id:'b',student_name:'Alex',score_percent:59}]:[];
 });
 assert.deepEqual(calls,['p','r']);
 assert.equal(cards.length,2);
 assert.deepEqual(cards.map(card=>card.rows.map(r=>[r.subject,r.remark])),[
  [['Maths','Pass'],['Science','Not graded']],[['Maths','Fail'],['Science','Not graded']]]);
 assert.match(examListMarkup([exam],{view:'past-results'}),/Download result card/);
 assert.doesNotMatch(examListMarkup([exam],{view:'work'}),/Download result card/);
});
