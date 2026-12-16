import test from 'node:test';
import assert from 'node:assert/strict';
import {resultCardSummary,drawExamResultCardPage} from '../school-exam-result-card.mjs';

const rows=[
 {subject:'Mathematics',scheduledAt:'2026-12-16T09:00:00Z',score:'88.50',remark:'Pass'},
 {subject:'English Language',scheduledAt:'2026-12-17T09:00:00Z',score:0,remark:'Fail'},
 {subject:'Science',score:null,remark:'Not graded'}
];

test('summary counts graded zero scores and excludes missing scores from the average',()=>{
 assert.deepEqual(resultCardSummary(rows),{released:3,graded:2,passed:1,failed:1,ungraded:1,average:44.25});
 assert.equal(resultCardSummary([{score:null,remark:'Not graded'}]).average,null);
 assert.equal(resultCardSummary([{score:75,remark:'Not set'}]).passed,0);
});

test('the page includes exam dates and remarks but does not disclose the threshold',()=>{
 const lines=[],g={scale(){},fillRect(){},fillText(value,x,y){lines.push({value,x,y});}};
 drawExamResultCardPage(g,{exam:{name:'Midterm',class_name:'Grade 8 A',time_zone:'UTC',passing_percentage:63.42},
  studentName:'Sample Pupil',rows,schoolName:'Example School',generatedAt:new Date('2026-12-20T00:00:00Z')},0,1);
 const copy=lines.map(l=>l.value).join('\n');
 for(const expected of ['Example School','Sample Pupil','Grade 8 A','Midterm','16 Dec 2026','88.5%','0%','44.25%','Pass','Fail','Not graded','20 Dec 2026','Page 1 of 1']) assert.ok(copy.includes(expected),expected);
 assert.doesNotMatch(copy,/63\.42|pass mark|passing percentage/i);
 assert.ok(lines.every(l=>l.x>=0&&l.x<=595&&l.y>=0&&l.y<=842));
});
