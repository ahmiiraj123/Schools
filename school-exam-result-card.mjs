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
const perPage=17;
function renderPage(g,{exam,studentName,rows,schoolName},index,count){
 const {w,h,scale}=size;g.scale(scale,scale);
 const box=(x,y,width,height,color)=>{g.fillStyle=color;g.fillRect(x,y,width,height);};
 const text=(value,x,y,font,color,max,alignment='left')=>{
  g.fillStyle=color;g.font=font;g.textAlign=alignment;g.fillText(String(value??''),x,y,max);
 };
 const dark='#173732',muted='#526962',line='#e4ede8';
 box(0,0,w,h,'#ffffff'); box(0,0,w,158,dark);box(40,38,22,3,'#92d6b6');
 text(schoolName||'School',40,62,'bold 12px sans-serif','#c5ead7',516);
 text('Examination result card',40,98,'bold 29px sans-serif','#ffffff',516);
 text(exam.name,40,128,'16px sans-serif','#e1f2e9',510);
 box(40,174,515,68,'#f0f6f2');
 text('STUDENT',55,194,'bold 9px sans-serif',muted,286);
 text(studentName,55,216,'bold 15px sans-serif',dark,285);
 text('CLASS',370,194,'bold 9px sans-serif',muted,165);
 text(exam.class_name,370,216,'bold 15px sans-serif',dark,165);
 box(40,263,515,30,dark);
 text('SUBJECT',53,282,'bold 10px sans-serif','#ffffff',230);
 text('SCORE',323,282,'bold 10px sans-serif','#ffffff',65);
 text('PASS MARK',399,282,'bold 10px sans-serif','#ffffff',72);
 text('REMARK',486,282,'bold 10px sans-serif','#ffffff',61);
 rows.slice(index*perPage,(index+1)*perPage).forEach((r,i)=>{
  const y=293+i*27;box(40,y,515,27,i%2?'#f5f8f6':'#ffffff');box(40,y+26,515,1,line);
  text(r.subject,53,y+17,'12px sans-serif',dark,252);
  text(r.score==null?'—':r.score+'%',323,y+17,'12px sans-serif',dark,68);
  text(exam.passing_percentage==null?'—':exam.passing_percentage+'%',399,y+17,'12px sans-serif',muted,72);
  text(r.remark,486,y+17,'bold 11px sans-serif',r.remark==='Fail'?'#963e35':r.remark==='Pass'?'#226745':muted,62);
 });
 box(40,782,515,1,line);
 text('Only released subject results are included.',40,802,'10px sans-serif',muted,395);
 text('Page '+(index+1)+' of '+count,555,802,'10px sans-serif',muted,90,'right');
}
export async function downloadExamResultCard(data){
 const pages=[],count=Math.ceil(data.rows.length/perPage),{w,h,scale}=size;
 if(!count)throw Error('There are no released subjects to download.');
 for(let i=0;i<count;i++){
  const c=document.createElement('canvas');c.width=w*scale;c.height=h*scale;
  const g=c.getContext('2d',{alpha:false});if(!g)throw Error('Cannot render the result card in this browser.');
  renderPage(g,data,i,count);
  const image=await new Promise(resolve=>c.toBlob(resolve,'image/jpeg',.92));
  if(!image)throw Error('Cannot export the result card in this browser.');
  pages.push(new Uint8Array(await image.arrayBuffer()));
 }
 const url=URL.createObjectURL(resultCardPDF(pages,w*scale,h*scale));
 const a=document.createElement('a');a.href=url;a.download='exam-result-card.pdf';
 document.body.append(a);a.click();a.remove();setTimeout(()=>URL.revokeObjectURL(url),60000);
}
