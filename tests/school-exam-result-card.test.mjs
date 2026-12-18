import test from 'node:test';
import assert from 'node:assert/strict';
import {resultCardSummary,drawExamResultCardPage,resultCardPDF} from '../school-exam-result-card.mjs';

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
test('first and continuation pages repeat subject headers and identity, not summary or rows',()=>{
 const fixture=Array.from({length:16},(_,i)=>({subject:'Subject '+(i+1),score:70,remark:'Pass'}));
 const render=i=>{const lines=[];const g={scale(){},fillRect(){},fillText(value,x,y){lines.push({value,x,y,font:this.font});}};
  drawExamResultCardPage(g,{exam:{name:'Winter Midterm',class_name:'Grade 8',time_zone:'UTC'},studentName:'Sample Student',
    rows:fixture,schoolName:'Example School',generatedAt:new Date('2026-12-20')},i,2);
  return lines;
 };
 const first=render(0),second=render(1);
 const has=(page,value)=>page.some(line=>line.value===value);
 assert.ok(has(first,'Average score')&&!has(second,'Average score'));
 assert.ok(has(first,'Subject 15')&&!has(first,'Subject 16'));
 assert.ok(!has(second,'Subject 15')&&has(second,'Subject 16'));
 for(const [i,page] of [first,second].entries()){
  for(const value of ['Example School','Sample Student','Winter Midterm','SUBJECT','EXAM DATE','SCORE','REMARK','Page '+(i+1)+' of 2'])assert.ok(has(page,value),value);
 }
 assert.ok(second.find(line=>line.value==='SUBJECT').y<first.find(line=>line.value==='SUBJECT').y);
});

test('PDF writer produces A4 pages with the exact page count and a valid cross-reference pointer',async()=>{
 const sample=new Uint8Array([255,216,255,217]);
 const pdf=resultCardPDF([sample,sample],1190,1684);
 const text=new TextDecoder().decode(await pdf.arrayBuffer());
 assert.equal(pdf.type,'application/pdf'); assert.match(text,/^%PDF-1\.4/);
 assert.match(text,/\/Count 2 \/Kids \[3 0 R 6 0 R\]/);
 assert.equal((text.match(/\/MediaBox \[0 0 595\.28 841\.89\]/g)||[]).length,2);
 const offset=Number(text.match(/startxref\n(\d+)/)[1]);
 const bytes=new Uint8Array(await pdf.arrayBuffer());
 assert.equal(new TextDecoder().decode(bytes.slice(offset,offset+4)),'xref');
});

test('optional verification draws a local QR and human reference on the first page only',()=>{
 const url='https://schools.example/verify.html?token=valid-test-token';
 const exam={name:'Midterm',class_name:'Grade 8',time_zone:'UTC'};
 const render=(verification,index)=>{const lines=[],rects=[];
  const g={scale(){},fillRect(...rect){rects.push(rect);},fillText(label){lines.push(label);}};
  drawExamResultCardPage(g,{exam,studentName:'Sample',rows,schoolName:'Example School',generatedAt:new Date('2026-12-20'),verification},index,2);
  return {lines,rects};
 };
 const first=render({url,reference:'RES-8A-DEMO'},0);
 assert.ok(first.lines.includes('Verify this result'));assert.ok(first.lines.includes('RES-8A-DEMO'));
 assert.ok(!first.lines.some(x=>x.includes('valid-test-token')));
 assert.ok(first.rects.filter(x=>x[0]>=435&&x[1]<145&&x[2]<4&&x[3]<4).length>100);
 assert.ok(!render({url,reference:'RES-8A-DEMO'},1).lines.includes('Verify this result'));
 assert.ok(!render({url:'javascript:alert(1)',reference:'RES-8A-DEMO'},0).lines.includes('Verify this result'));
 assert.ok(!render(null,0).lines.includes('Verify this result'));
});
