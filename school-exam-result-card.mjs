// A self-contained PDF. Rendering into a high-resolution canvas preserves names in any
// script the device can display; no student data is sent to a third-party PDF service.
const ascii=new TextEncoder();
export function resultCardPDF(jpegs,width,height){
 const parts=[],offsets=[0];let length=0;
 const append=x=>{const bytes=typeof x==='string'?ascii.encode(x):x;parts.push(bytes);length+=bytes.byteLength;};
 const object=(id,...body)=>{offsets[id]=length;append(id+' 0 obj\n');body.forEach(append);append('\nendobj\n');};
 const pages=jpegs.map((_,i)=>3+i*3);
 append('%PDF-1.4\n');
 object(1,'<< /Type /Catalog /Pages 2 0 R >>');
 object(2,'<< /Type /Pages /Count '+pages.length+' /Kids ['+pages.map(i=>i+' 0 R').join(' ')+'] >>');
 for(let i=0;i<pages.length;i++){
  const id=pages[i],photo=jpegs[i],content='q 595.28 0 0 841.89 0 0 cm /PageArt Do Q\n';
  object(id,'<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595.28 841.89] /Resources << /XObject << /PageArt '+(id+1)+' 0 R >> >> /Contents '+(id+2)+' 0 R >>');
  object(id+1,'<< /Type /XObject /Subtype /Image /Width '+width+' /Height '+height+' /ColorSpace /DeviceRGB /BitsPerComponent 8 /Filter /DCTDecode /Length '+photo.length+' >>\nstream\n',photo,'\nendstream');
  object(id+2,'<< /Length '+content.length+' >>\nstream\n'+content+'endstream');
 }
 const start=length;
 append('xref\n0 '+offsets.length+'\n0000000000 65535 f \n'+offsets.slice(1).map(x=>String(x).padStart(10,'0')+' 00000 n \n').join(''));
 append('trailer\n<< /Root 1 0 R /Size '+offsets.length+' >>\nstartxref\n'+start+'\n%%EOF\n');
 return new Blob(parts,{type:'application/pdf'});
}
const size={w:595,h:842,scale:2};
const perPage=15;
const scoreNumber=value=>value==null||String(value).trim()===''||!Number.isFinite(Number(value))?null:Number(value);
const pct=value=>value==null?'—':new Intl.NumberFormat('en-GB',{maximumFractionDigits:2}).format(value)+'%';
function reportDate(value,zone){
 const date=value==null?null:new Date(value);
 if(!date||!Number.isFinite(+date))return '—';
 const format={day:'2-digit',month:'short',year:'numeric'};
 try{return new Intl.DateTimeFormat('en-GB',{...format,timeZone:zone||undefined}).format(date);}
 catch{return new Intl.DateTimeFormat('en-GB',format).format(date);}
}
export function resultCardSummary(rows){
 const values=rows.map(row=>scoreNumber(row.score)).filter(n=>n!==null);
 return {released:rows.length,graded:values.length,
  passed:rows.filter(r=>scoreNumber(r.score)!==null&&r.remark==='Pass').length,
  failed:rows.filter(r=>scoreNumber(r.score)!==null&&r.remark==='Fail').length,
  ungraded:rows.length-values.length,
  average:values.length?values.reduce((sum,n)=>sum+n,0)/values.length:null};
}
export function drawExamResultCardPage(g,{exam,studentName,rows,schoolName,generatedAt},index,count){
 const {w,h,scale}=size;
 g.scale(scale,scale);
 const ink='#132921',green='#215943',muted='#50645a',line='#dce6e0',pale='#f3f7f4',white='#ffffff';
 const box=(x,y,width,height,color)=>{g.fillStyle=color;g.fillRect(x,y,width,height);};
 const text=(value,x,y,font,color,max,alignment='left')=>{
  g.fillStyle=color;g.font=font;g.textAlign=alignment;g.fillText(String(value??''),x,y,max);
 };
 const label=(value,x,y,max=220)=>text(value,x,y,'bold 9px sans-serif',muted,max);
 const rowStart=333,rowHeight=27;
 const totals=resultCardSummary(rows);
 const publication=rows.map(r=>Date.parse(r.releasedAt)).filter(Number.isFinite);
 const latest=publication.length?Math.max(...publication):null;
 box(0,0,w,h,white);
 box(0,0,w,7,green);
 box(40,40,3,55,'#78a88e');
 text(schoolName||'School',53,53,'bold 12px sans-serif',green,500);
 text('Examination result card',53,86,'bold 28px sans-serif',ink,500);
 text(exam.name,53,110,'14px sans-serif',muted,500);
 box(40,131,515,1,line);
 label('STUDENT',40,151,275);label('CLASS',350,151,205);
 text(studentName,40,174,'bold 17px sans-serif',ink,286);
 text(exam.class_name,350,174,'bold 17px sans-serif',ink,205);
 text(latest==null?'Released results only':'Results last released: '+reportDate(latest,exam.time_zone),40,196,'10px sans-serif',muted,300);
 text('Generated: '+reportDate(generatedAt,exam.time_zone),555,196,'10px sans-serif',muted,195,'right');
 const metrics=[['GRADED SUBJECTS',totals.graded+' / '+totals.released],['AVERAGE SCORE',pct(totals.average)],['PASSED',String(totals.passed)],['FAILED',String(totals.failed)]];
 metrics.forEach(([title,value],i)=>{
  const x=40+i*130;
  box(x,214,125,57,pale);label(title,x+11,233,103);
  text(value,x+11,255,'bold 17px sans-serif',ink,103);
 });
 text('Subject results',40,293,'bold 13px sans-serif',ink,350);
 box(40,304,515,29,green);
 text('SUBJECT',52,323,'bold 9px sans-serif',white,205);
 text('EXAM DATE',263,323,'bold 9px sans-serif',white,95);
 text('SCORE',426,323,'bold 9px sans-serif',white,57,'right');
 text('REMARK',461,323,'bold 9px sans-serif',white,83);
 rows.slice(index*perPage,(index+1)*perPage).forEach((r,i)=>{
  const y=rowStart+i*rowHeight,score=scoreNumber(r.score), remark=score===null?'Not graded':r.remark==='Not set'?'—':r.remark;
  box(40,y,515,rowHeight,i%2?pale:white);box(40,y+rowHeight-1,515,1,line);
  text(r.subject,52,y+17,'12px sans-serif',ink,195);
  text(reportDate(r.scheduledAt,exam.time_zone),263,y+17,'11px sans-serif',muted,94);
  text(pct(score),426,y+17,'bold 11px sans-serif',ink,62,'right');
  if(remark==='Pass'||remark==='Fail'){
   const passed=remark==='Pass';
   box(454,y+5,47,17,passed?'#e7f4eb':'#fbeee9');
   text(remark,477.5,y+17,'bold 10px sans-serif',passed?'#245e41':'#963e35',40,'center');
  }else text(remark,461,y+17,'11px sans-serif',muted,86);
 });
 box(40,773,515,1,line);
 text('The average includes recorded scores only. Unreleased subjects are not included.',40,790,'9px sans-serif',muted,515);
 text('Private student record',40,811,'9px sans-serif',muted,285);
 text('Page '+(index+1)+' of '+count,555,811,'9px sans-serif',muted,90,'right');
}
export async function downloadExamResultCard(data){
 const generatedAt=new Date(),pages=[],count=Math.ceil(data.rows.length/perPage),{w,h,scale}=size;
 if(!count)throw Error('There are no released subjects to download.');
 for(let i=0;i<count;i++){
  const c=document.createElement('canvas');c.width=w*scale;c.height=h*scale;
  const g=c.getContext('2d',{alpha:false});if(!g)throw Error('Cannot render the result card in this browser.');
  drawExamResultCardPage(g,{...data,generatedAt},i,count);
  const image=await new Promise(resolve=>c.toBlob(resolve,'image/jpeg',.92));
  if(!image)throw Error('Cannot export the result card in this browser.');
  pages.push(new Uint8Array(await image.arrayBuffer()));
 }
 const url=URL.createObjectURL(resultCardPDF(pages,w*scale,h*scale));
 const a=document.createElement('a');a.href=url;a.download=(String(data.exam.name??'Exam').replace(/[^a-z0-9]+/gi,'-').replace(/^-|-$/g,'').slice(0,60)||'Exam')+'-result-card.pdf';
 document.body.append(a);a.click();a.remove();setTimeout(()=>URL.revokeObjectURL(url),60000);
}
