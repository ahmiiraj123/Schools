import test from 'node:test';
import assert from 'node:assert/strict';
import {writeFile} from 'node:fs/promises';
import {createAttendanceRosterPdf} from '../school-attendance-roster-pdf.mjs';

const tinyJpeg=Buffer.from('/9j/4AAQSkZJRgABAQAAAQABAAD/2wBDAAoHBwgHBgoICAgLCgoLDhgQDg0NDh0VFhEYIx8lJCIfIiEmKzcvJik0KSEiMEExNDk7Pj4+JS5ESUM8SDc9Pjv/wAALCAACAAIBAREA/8QAFAABAAAAAAAAAAAAAAAAAAAAB//EABQQAQAAAAAAAAAAAAAAAAAAAAD/2gAIAQEAAD8AZn//2Q==','base64');
const rows=Array.from({length:51},(_,i)=>({display_name:i===50?'عائشہ خان · 王小明':'Pupil '+(i+1),student_number:'S'+(i+1),class_name:'8A',branch_name:'Barnala',status:'absent'}));
const data={rows,schoolName:'Example School',branchName:'Barnala',className:'8A',day:'2026-12-17',filterLabel:'Absent'};
function fixture(){
 const pages=[];
 return {pages,doc:{createElement(tag){
  assert.equal(tag,'canvas');const text=[];pages.push(text);
  return {getContext:()=>({scale(){},fillRect(){},fillText:(label)=>text.push(label)}),toBlob:callback=>callback(new Blob([tinyJpeg],{type:'image/jpeg'}))};
 }}};
}
test('actual A4 PDF container has three numbered pages, all records, Unicode and repeated headers',async()=>{
 const {pages,doc}=fixture();const pdf=await createAttendanceRosterPdf(data,doc);
 assert.equal(pdf.type,'application/pdf');
 const encoded=await pdf.text();assert.ok(encoded.startsWith('%PDF-1.4'));
 assert.match(encoded,/\/Type \/Pages \/Count 3\b/);
 assert.match(encoded,/\/MediaBox \[0 0 595\.28 841\.89\]/);
 assert.match(encoded,/%%EOF\s*$/);
 assert.equal(pages.length,3);
 pages.forEach((page,i)=>{
  for(const label of ['Example School','8A · Barnala','Absent','17 December 2026 (UTC)','Student name','Student ID','Class','Branch','Status','Page '+(i+1)+' of 3'])assert.ok(page.includes(label),label);
 });
 assert.equal(pages.flat().filter(v=>/^S\d+$/.test(v)).length,51);
 assert.ok(pages[2].includes(rows[50].display_name));
 if(process.env.ATTENDANCE_TEST_PDF)await writeFile(process.env.ATTENDANCE_TEST_PDF,new Uint8Array(await pdf.arrayBuffer()));
});
test('cancels PDF construction on scope change and refuses empty PDF',async()=>{
 const {pages,doc}=fixture();
 assert.equal(await createAttendanceRosterPdf(data,doc,()=>pages.length===0),null);
 assert.equal(pages.length,1);await assert.rejects(createAttendanceRosterPdf({...data,rows:[]},doc));
});
