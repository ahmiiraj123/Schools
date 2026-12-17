const kinds=new Set(['paragraph','heading','bullet','number','table','bar','line']);
const str=(x,max=4000)=>typeof x==='string'?x.slice(0,max):'';
const rows=(x,n)=>Array.isArray(x)?x.slice(0,n):[];
const blank=()=>({version:1,mode:'auto',title:'',subject:'',date:'',start:'',end:'',instructions:'',sections:[{name:'Section A',questions:[{text:'',marks:''}]}],blocks:[]});
export function normalizePaper(x){
 const doc=blank();if(x?.version!==1)return doc;
 for(const k of ['title','subject','date','start','end','instructions'])doc[k]=str(x[k],k==='instructions'?4000:k==='title'?140:180);
 doc.mode=x.mode==='manual'?'manual':'auto';
 doc.sections=rows(x.sections,12).map(s=>({name:str(s?.name,120),questions:rows(s?.questions,50).map(q=>({text:str(q?.text),marks:str(q?.marks,12)}))}));
 doc.blocks=rows(x.blocks,100).filter(b=>kinds.has(b?.kind)).map(b=>({
  kind:b.kind,text:str(b.text),bold:b.bold===true,italic:b.italic===true,underline:b.underline===true,
  cells:rows(b.cells,20).map(r=>rows(r,10).map(c=>str(c,300))),points:rows(b.points,20).map(p=>({label:str(p?.label,40),value:str(p?.value,24)})),
  marks:rows(b.marks,120).filter(m=>Number.isInteger(m?.start)&&Number.isInteger(m?.end)&&m.start>=0&&m.end>m.start&&['bold','italic','underline'].includes(m.style)).map(({start,end,style})=>({start,end,style}))
 }));
 return doc;
}
const clock=t=>/^([01]\d|2[0-3]):[0-5]\d$/.test(t)?+t.slice(0,2)*60+(+t.slice(3)):null;
export function paperDetails(model,subjects){
 const a=clock(model.start),b=clock(model.end),subject=subjects.find(s=>s.id===model.subject)?.name||'';
 const marks=model.sections.flatMap(s=>s.questions).filter(q=>q.marks.trim()!=='');
 return {subject,minutes:a!==null&&b!==null&&b>a?b-a:null,total:marks.length&&marks.every(q=>/^\d+(\.\d{1,2})?$/.test(q.marks))?marks.reduce((a,q)=>a+Number(q.marks),0):null};
}
function piece(doc,tag,text='',cls=''){
 const el=doc.createElement(tag);el.textContent=text;if(cls)el.className=cls;return el;
}
function graph(doc,block){
 const points=block.points.filter(p=>p.label.trim()&&p.value.trim()&&Number.isFinite(Number(p.value))&&Math.abs(Number(p.value))<=1e9).map(p=>[p.label,Number(p.value)]);
 if(!points.length)return piece(doc,'p','No graph data entered.','muted');
 const make=(tag,attrs={})=>{const n=doc.createElementNS('http://www.w3.org/2000/svg',tag);for(const [k,v] of Object.entries(attrs))n.setAttribute(k,String(v));return n;};
 const w=640,h=240,step=560/points.length,min=Math.min(0,...points.map(p=>p[1])),max=Math.max(1,...points.map(p=>p[1])),y=v=>194-(v-min)*150/(max-min),xx=i=>40+step*(i+.5);
 const figure=piece(doc,'figure','','paper-graph'),svg=make('svg',{viewBox:'0 0 '+w+' '+h,role:'img','aria-label':block.kind==='line'?'Line graph':'Bar graph'});
 svg.append(make('line',{x1:40,x2:600,y1:y(0),y2:y(0),stroke:'#43546b'}),make('line',{x1:40,x2:40,y1:35,y2:194,stroke:'#43546b'}));
 if(block.kind==='line')svg.append(make('polyline',{points:points.map((p,i)=>xx(i)+','+y(p[1])).join(' '),fill:'none',stroke:'#284484','stroke-width':3}));
 points.forEach(([name,v],i)=>{
  const x=xx(i),at=y(v);
  if(block.kind==='bar')svg.append(make('rect',{x:x-step*.29,y:Math.min(at,y(0)),width:step*.58,height:Math.abs(y(0)-at),fill:'#284484'}));
  else svg.append(make('circle',{cx:x,cy:at,r:4,fill:'#284484'}));
  if(points.length<=8){const l=make('text',{x,y:at-7,'text-anchor':'middle','font-size':13});l.textContent=String(v);svg.append(l);}
  const l=make('text',{x,y:218,'text-anchor':'middle','font-size':points.length>10?9:12});l.textContent=name.length>10?name.slice(0,9)+'…':name;svg.append(l);
 });
 figure.append(svg,piece(doc,'figcaption',points.map(([k,v])=>k+': '+v).join(' · ')));return figure;
}
function content(doc,block,n){
 const cuts=[...new Set([0,block.text.length,...block.marks.flatMap(m=>[m.start,m.end]).filter(i=>i<=block.text.length)])].sort((a,b)=>a-b);
 for(let i=0;i+1<cuts.length;i++){
  const from=cuts[i],to=cuts[i+1];
  let part=piece(doc,'span',block.text.slice(from,to));
  for(const [style,tag] of [['bold','strong'],['italic','em'],['underline','u']]){
   if(block[style]||block.marks.some(m=>m.style===style&&m.start<=from&&m.end>=to)){const wrap=piece(doc,tag);wrap.append(part);part=wrap;}
  }
  n.append(part);
 }
}
export function renderPaper(doc,model,{schoolName='',timeZone='',subjects=[]}={}){
 const details=paperDetails(model,subjects),sheet=piece(doc,'article','','paper-a4'),header=piece(doc,'header','','paper-sheet-header');
 header.append(piece(doc,'p',schoolName,'paper-school-name'),piece(doc,'h1',model.title||'Examination paper'));
 const meta=[details.subject,model.date,model.start&&model.end?model.start+'–'+model.end+(timeZone?' ('+timeZone+')':''):'',details.minutes===null?'':details.minutes+' minutes',model.mode==='auto'&&details.total!==null?'Total marks: '+details.total:''];
 header.append(piece(doc,'p',meta.filter(Boolean).join(' · '),'paper-sheet-meta'));sheet.append(header);
 if(model.instructions)sheet.append(piece(doc,'p',model.instructions,'paper-instructions'));
 if(model.mode==='auto'){
  for(const s of model.sections){const section=piece(doc,'section','','paper-question-section'),list=piece(doc,'ol');
   section.append(piece(doc,'h2',s.name||'Section'));
   for(const q of s.questions){const li=piece(doc,'li'),row=piece(doc,'div','','paper-question');row.append(piece(doc,'span',q.text));if(q.marks.trim())row.append(piece(doc,'small','['+q.marks+']'));li.append(row);list.append(li);}
   section.append(list);sheet.append(section);
  }
 }else{
  let list=null,last='';
  for(const b of model.blocks){
   if(b.kind==='bullet'||b.kind==='number'){
    if(!list||last!==b.kind){list=piece(doc,b.kind==='bullet'?'ul':'ol');sheet.append(list);}
    const li=piece(doc,'li');content(doc,b,li);list.append(li);last=b.kind;continue;
   }
   list=null;last='';
   if(b.kind==='table'){
    const t=piece(doc,'table','','paper-table');b.cells.forEach((r,i)=>{const tr=piece(doc,'tr');for(const c of r){const cell=piece(doc,i===0?'th':'td',c);if(i===0)cell.scope='col';tr.append(cell);}t.append(tr);});sheet.append(t);
   }else if(b.kind==='line'||b.kind==='bar')sheet.append(graph(doc,b));
   else{const n=piece(doc,b.kind==='heading'?'h2':'p');content(doc,b,n);sheet.append(n);}
  }
 }
 return sheet;
}

export async function mountPaperBuilder(root,{active,schoolName,timeZone,subjects,list,load,save,errorText=()=>''}){
 if(!active())return;
 const doc=root.ownerDocument,ctx={schoolName,timeZone,subjects},e=(tag,text,cls)=>piece(doc,tag,text,cls);
 if(!doc.querySelector('link[data-paper-style]')){
  const style=doc.createElement('link');style.rel='stylesheet';style.href='./school-paper-builder.css?v=studio-1';
  style.setAttribute('data-paper-style','');doc.head.append(style);
 }
 const bar=e('header','','paper-studio-header'),status=e('p','','note'),drafts=e('div','','paper-drafts-list'),
  draftShelf=e('details','','paper-draft-shelf'),mode=e('nav','','paper-mode-switch'),
  flow=e('nav','','paper-flow'),edit=e('div','','stack'),preview=e('div','','paper-preview');
 const heading=e('div','','paper-studio-title'),actions=e('div','','row paper-studio-actions'),previewPanel=e('section','','paper-preview-panel stack');
 draftShelf.append(e('summary','Private drafts'),drafts);
 heading.append(e('p','EXAM WORKSPACE','paper-studio-kicker'),e('h2','Paper studio'),e('p',schoolName+' · Owner workspace','paper-studio-muted'));
 bar.append(heading,actions);
 status.setAttribute('role','status');status.hidden=true;
 root.classList.add('school-paper-builder');
 mode.setAttribute('aria-label','Paper formatting mode');flow.setAttribute('aria-label','Paper creation steps');
 root.replaceChildren(bar,draftShelf,mode,flow,status,edit,previewPanel);
 let model=blank(),record=null,dirty=false,busy=false,seq=0,step='details',meta,main;
 const say=(message='')=>{if(active()){status.hidden=!message;status.textContent=message;}};
 const b=(text,fn,cls='quiet')=>{const n=e('button',text,cls);n.type='button';n.addEventListener('click',fn);return n;};
 const stepButtons=new Map(),modeButtons=new Map();
 function setStep(key,focus=false){
  if(!active())return;
  step=key;
  if(meta)meta.hidden=step!=='details';if(main)main.hidden=step!=='content';
  previewPanel.hidden=step!=='preview';
  for(const [id,button] of stepButtons){
   if(id===step)button.setAttribute('aria-current','step');else button.removeAttribute('aria-current');
  }
  if(focus)stepButtons.get(key)?.focus();
 }
 for(const [key,label] of [['details','1  Paper details'],['content','2  Paper content'],['preview','3  A4 preview']]){
  const node=b(label,()=>setStep(key),'paper-step');stepButtons.set(key,node);flow.append(node);
 }
 for(const [key,label,detail] of [['auto','Auto formatting','Build from sections and questions'],['manual','Manual formatting','Lay out the paper with editing blocks']]){
  const node=b('',()=>{if(active()&&model.mode!==key){model.mode=key;change(true);}},'paper-mode-option');
  node.append(e('strong',label),e('small',detail));modeButtons.set(key,node);mode.append(node);
 }
 const okay=()=>!dirty||doc.defaultView.confirm('Leave the current paper without saving its changes?');
 const refreshPreview=()=>preview.replaceChildren(renderPaper(doc,model,ctx));
 const change=(structural=false)=>{dirty=true;structural?draw():refreshPreview();};
 const error=(ex,fallback)=>{say(errorText(ex)||fallback);};
 function field(label,value,write,{type='text',area=false,options=null}={}){
  const wrap=e('label',label),i=e(options?'select':area?'textarea':'input');if(!area&&!options)i.type=type;
  if(options)for(const [id,title] of options){const o=e('option',title);o.value=id;i.append(o);}
  i.value=value;
  if(area){i.rows=3;i.maxLength=4000;}
  i.addEventListener('input',()=>{write(i.value);change();});wrap.append(i);
  return [wrap,i];
 }
 const f=(label,val,write,opts)=>field(label,val,write,opts)[0];
 function erase(arr,i){arr.splice(i,1);change(true);}
 const newBlock=kind=>({kind,text:'',bold:false,italic:false,underline:false,marks:[],cells:[['',''],['','']],points:[{label:'',value:''}]});
 function draw(){
  if(!active())return;
  meta=e('section','','card stack paper-detail-card');const fields=e('div','','paper-fields');
  meta.append(e('h2','Paper details'),e('p','Set the header and exam timing shown on the printed paper.','muted'));
  const specs=[['Paper title','title'],['Subject','subject',{options:[['','Select subject'],...subjects.map(s=>[s.id,s.name])]}],['Exam date','date',{type:'date'}],['Start time','start',{type:'time'}],['End time','end',{type:'time'}]];
  for(const [label,key,opts] of specs)fields.append(f(label,model[key],v=>model[key]=str(v,key==='title'?140:180),opts));
  meta.append(fields,e('p','School: '+schoolName+(timeZone?' · Times use '+timeZone:''),'muted'),f('Instructions',model.instructions,v=>model.instructions=v,{area:true}));
  meta.append(b('Continue to paper content',()=>setStep('content',true),'action paper-next'));
  for(const [key,node] of modeButtons)node.setAttribute('aria-pressed',String(model.mode===key));
  main=e('section','',model.mode==='manual'?'card stack paper-manual-editor':'card stack paper-guided-editor');
  if(model.mode==='auto'){
   main.append(e('h2','Sections and questions'),e('p','Add as many sections and questions as you need, then choose Create paper.','muted'));
   model.sections.forEach((s,si)=>{
    const box=e('section','','paper-editor-block stack'),controls=e('div','','row');
    controls.append(b('Remove section',()=>erase(model.sections,si)));
    box.append(f('Section '+(si+1)+' heading',s.name,v=>s.name=str(v,120)),controls);
    s.questions.forEach((q,qi)=>{
     const row=e('div','','paper-question-editor');
     row.append(f('Question '+(qi+1),q.text,v=>q.text=v,{area:true}),f('Marks',q.marks,v=>q.marks=str(v,12)),b('Remove question',()=>erase(s.questions,qi)));box.append(row);
    });
    if(s.questions.length<50)box.append(b('Add question',()=>{s.questions.push({text:'',marks:''});change(true);}));
    main.append(box);
   });
   if(model.sections.length<12)main.append(b('Add section',()=>{model.sections.push({name:'Section '+String.fromCharCode(65+model.sections.length),questions:[{text:'',marks:''}]});change(true);}));
  }else{
   const add=e('div','','row paper-insert-tools');add.setAttribute('aria-label','Insert paper content');
   main.append(e('h2','Paper editor'),e('p','Add content blocks. To format part of a paragraph, select text before using the formatting buttons. The A4 preview updates as you type.','muted'));
   for(const [kind,label] of [['paragraph','Paragraph'],['heading','Heading'],['bullet','Bullet item'],['number','Numbered item'],['table','Table'],['bar','Bar graph'],['line','Line graph']])add.append(b(label,()=>{if(model.blocks.length<100){model.blocks.push(newBlock(kind));change(true);}}));
   main.append(add);
   model.blocks.forEach((v,j)=>{
    const box=e('section','','paper-editor-block stack'),options=e('div','','row');
    options.append(e('strong',v.kind==='bullet'?'Bullet item':v.kind==='number'?'Numbered item':v.kind==='bar'?'Bar graph':v.kind==='line'?'Line graph':v.kind));
    for(const [shift,label] of [[-1,'Move up'],[1,'Move down']])if(model.blocks[j+shift])options.append(b(label,()=>{[model.blocks[j],model.blocks[j+shift]]=[model.blocks[j+shift],model.blocks[j]];change(true);}));
    options.append(b('Remove block',()=>erase(model.blocks,j)));box.append(options);
    if(v.kind==='table'){
     for(let r=0;r<v.cells.length;r++){
      const group=e('div','','paper-table-editor');
      v.cells[r].forEach((cell,c)=>group.append(f((r===0?'Header':'Row '+r)+', column '+(c+1),cell,x=>v.cells[r][c]=str(x,300))));
      if(r>0)group.append(b('Remove row',()=>erase(v.cells,r)));box.append(group);
     }
     if(v.cells.length<20)box.append(b('Add row',()=>{v.cells.push(v.cells[0].map(()=>''));change(true);}));
     if(v.cells[0]?.length<10)box.append(b('Add column',()=>{v.cells.forEach(row=>row.push(''));change(true);}));
     if(v.cells[0]?.length>1)box.append(b('Remove last column',()=>{v.cells.forEach(row=>row.pop());change(true);}));
    }else if(v.kind==='bar'||v.kind==='line'){
     v.points.forEach((p,i)=>{
      const line=e('div','','paper-table-editor');line.append(f('Label '+(i+1),p.label,x=>p.label=str(x,40)),f('Value '+(i+1),p.value,x=>p.value=str(x,24)),b('Remove value',()=>erase(v.points,i)));box.append(line);
     });
     if(v.points.length<20)box.append(b('Add value',()=>{v.points.push({label:'',value:''});change(true);}));
    }else{
     const [inputWrap,i]=field('Text',v.text,text=>{
      const old=v.text;let from=0,tail=0;
      while(from<Math.min(old.length,text.length)&&old[from]===text[from])from++;
      while(tail<Math.min(old.length-from,text.length-from)&&old[old.length-1-tail]===text[text.length-1-tail])tail++;
      const oldEnd=old.length-tail,newEnd=text.length-tail,delta=newEnd-oldEnd;
      const move=index=>index<=from?index:index>=oldEnd?index+delta:newEnd;
      v.marks=v.marks.map(mark=>({...mark,start:move(mark.start),end:move(mark.end)})).filter(m=>m.end>m.start);
      v.text=text;
     },{area:true});
     const tools=e('div','','row');
     for(const [style,label] of [['bold','Bold'],['italic','Italic'],['underline','Underline']]){
      const apply=b(label,()=>{
       const start=i.selectionStart,end=i.selectionEnd;
       if(end>start){const prior=v.marks.findIndex(m=>m.style===style&&m.start===start&&m.end===end);if(prior>=0)v.marks.splice(prior,1);else if(v.marks.length<120)v.marks.push({start,end,style});i.focus();i.setSelectionRange(start,end);}
       else v[style]=!v[style];
       apply.setAttribute('aria-pressed',String(v[style]));change();
      });
      apply.setAttribute('aria-pressed',String(v[style]));tools.append(apply);
     }
     box.append(inputWrap,tools);
    }
    main.append(box);
   });
  }
  main.append(b('Create paper',create,'action paper-next'));
  edit.replaceChildren(meta,main);setStep(step);refreshPreview();
 }
 const address=()=>model.title.trim();
 function validate(final){
  const m=model;
  if(!address())return 'Enter a paper title.';
  if(!final)return '';
  if(!subjects.some(s=>s.id===m.subject)||!/^\d{4}-\d{2}-\d{2}$/.test(m.date)||paperDetails(m,subjects).minutes===null)return 'Choose a subject and exam date, and set an end time after the start time.';
  if(m.mode==='auto'){
   if(!m.sections.length||m.sections.some(s=>!s.name.trim()||!s.questions.length||s.questions.some(q=>!q.text.trim())))return 'Each section needs a heading and at least one complete question.';
   if(m.sections.some(s=>s.questions.some(q=>q.marks.trim()&&!/^\d+(\.\d{1,2})?$/.test(q.marks))))return 'Marks must be numbers of zero or more, with up to two decimal places.';
  }else if(!m.blocks.some(v=>v.text.trim()||v.cells.some(r=>r.some(x=>x.trim()))||v.points.some(p=>p.label.trim()&&p.value.trim()&&Number.isFinite(Number(p.value)))))return 'Add some paper content before printing.';
  return '';
 }
 async function reload(){
  const n=++seq;
  try{
   const items=await list();if(!active()||seq!==n)return;
   drafts.replaceChildren(...items.map(r=>b(r.title,()=>void open(r.id))));
   if(!items.length)drafts.append(e('p','No saved papers yet.','muted'));
   if(record)drafts.append(e('span','Editing: '+record.title,'muted'));
  }catch(ex){if(active()&&seq===n)error(ex,'Drafts could not be loaded.');}
 }
 async function open(id){
  if(!active()||busy||!okay())return;
  busy=true;say('Loading paper…');
  try{const r=await load(id);if(!active())return;record=r;model=normalizePaper(r.document);if(!model.title)model.title=r.title;dirty=false;step='details';draftShelf.open=false;draw();say();await reload();}
  catch(ex){if(active())error(ex,'Paper could not be opened.');}
  finally{busy=false;}
 }
 function create(){
  const message=validate(true);if(message){say(message);return;}
  say('Paper preview ready. Review it, then choose Print / Save PDF.');
  refreshPreview();setStep('preview',true);
 }
 function print(){
  const message=validate(true);if(message){say(message);return;}
  const copy=e('div','','school-paper-print');copy.append(renderPaper(doc,model,ctx));doc.body.append(copy);doc.body.classList.add('school-paper-printing');
  try{doc.defaultView.print();}finally{doc.body.classList.remove('school-paper-printing');copy.remove();}
 }
 async function persist(){
  if(!active()||busy)return;
  const reason=validate(false);if(reason){say(reason);return;}
  const snapshot=normalizePaper(model),data=JSON.stringify(snapshot);
  if(new TextEncoder().encode(data).length>250000){say('Paper is too large to save. Shorten the text or remove some blocks.');return;}
  busy=true;saveButton.disabled=true;say('Saving draft…');
  try{
   const r=await save({id:record?.id??null,title:address(),document:snapshot,updated_at:record?.updated_at??null});if(!active())return;
   record=r;dirty=JSON.stringify(normalizePaper(model))!==data;say(dirty?'Draft saved. Newer edits are not yet saved.':'Private draft saved.');await reload();
  }catch(ex){if(active())error(ex,'Draft was not saved. Your work is still here.');}
  finally{busy=false;saveButton.disabled=false;}
 }
 const saveButton=b('Save private draft',persist);
 actions.append(b('New paper',()=>{if(active()&&!busy&&okay()){record=null;model=blank();dirty=false;step='details';draftShelf.open=false;say();draw();void reload();}}),saveButton);
 const pvHeading=e('div','','paper-preview-heading');const pvTitle=e('div');
 pvTitle.append(e('h2','A4 preview'),e('p','Review the layout before printing or saving a PDF.','muted'));
 pvHeading.append(pvTitle,b('Print / Save PDF',print,'action'));previewPanel.append(pvHeading,preview);
 draw();await reload();
}
