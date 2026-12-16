const esc=x=>String(x??'').replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
const array=x=>Array.isArray(x)?x:[];
const option=(id,label)=>'<option value="'+esc(id)+'">'+esc(label)+'</option>';
const dateText=value=>{const d=new Date(value);return Number.isFinite(+d)?d.toLocaleString():'Not scheduled';};
const pageSize=30, marksSize=50;
const button=(key,label,id='')=>'<button type="button" class="quiet" data-exam-action="'+key+'" data-id="'+esc(id)+'">'+label+'</button>';
export function examListMarkup(exams){
 return exams.length?exams.map(e=>'<article class="card"><div class="row"><div><h2>'+esc(e.name)+'</h2><p class="muted">'+esc(e.class_name)+' · '+array(e.papers).length+' subject'+(array(e.papers).length===1?'':'s')+'</p></div>'+button('open','Open exam',e.id)+'</div></article>').join(''):'<p class="empty">No exams to show.</p>';
}
function paperListMarkup(exam,editable){
 return '<section class="card"><div class="row">'+button('back','Back to exams')+
  (editable&&!exam.legacy?button('add','Add subjects'):'')+'</div><h2>'+esc(exam.name)+'</h2><p>'+esc(exam.class_name)+'</p>'+
  '<div class="scroll"><table class="table"><thead><tr><th>Subject</th><th>Scheduled</th><th>Results</th><th></th></tr></thead><tbody>'+
  array(exam.papers).map(p=>'<tr><td>'+esc(p.subject)+'</td><td>'+esc(dateText(p.scheduled_at))+'</td><td>'+ (p.published?'Published':'Draft')+'</td><td>'+
   button('paper',editable&&!p.published?'Record marks':'View results',p.id)+'</td></tr>').join('')+'</tbody></table></div></section><div data-exam-paper></div>';
}
function paperChoices(subjects){
 if(!subjects.length)return '<p class="empty">No more subjects are assigned to this class.</p>';
 return '<fieldset><legend>Subjects and dates (your local time)</legend>'+subjects.map(s=>'<div class="row"><label><input type="checkbox" name="subject" value="'+esc(s.id)+'"> '+esc(s.name)+'</label><label data-paper-time hidden>'+esc(s.name)+' date and time<input type="datetime-local" name="when-'+esc(s.id)+'" disabled></label></div>').join('')+'</fieldset>';
}
export async function mountSchoolExams(root,{active,editable,read,write,loadClasses,loadSubjects,loadMarks,loadStudents,errorText}){
 let exams=[],selected=null,selectedPaper=null,offset=0,markOffset=0,sequence=0,busy=false,more=false;
 const live=n=>active()&&sequence===n;
 root.innerHTML='<div data-exam-list></div><div data-exam-dialog></div><p role="status" data-exam-status></p>';
 const pane=root.querySelector('[data-exam-list]'),dialog=root.querySelector('[data-exam-dialog]'),status=root.querySelector('[data-exam-status]');
 const say=t=>{if(active())status.textContent=t??'';};
 const fail=e=>say(errorText(e));
 function drawList(){
  selected=selectedPaper=null;
  pane.innerHTML=(editable?'<div class="row">'+button('create','Create exam')+'</div>':'')+examListMarkup(exams)+
   '<div class="row">'+(offset?button('prev','Previous'):'')+(more?button('next','Next'):'')+'</div>';
 }
 async function reload(wanted=null,notice=null){
  const n=++sequence;
  const rows=await read(pageSize+1,offset);
  if(!live(n))return;
  if(!Array.isArray(rows))throw Error('Exams are unavailable');
  exams=rows.slice(0,pageSize);more=rows.length>pageSize;
  selected=wanted?exams.find(e=>e.id===wanted)??null:null;
  if(selected)pane.innerHTML=paperListMarkup(selected,editable);else drawList();
  if(notice)say(notice);
 }
 function closeEditor(){const d=dialog.querySelector('dialog');d?.close();dialog.replaceChildren();}
 async function editor(add){
  const n=++sequence;
  const classes=add?[{id:selected.class_id,name:selected.class_name}]:await loadClasses();
  if(!live(n))return;
  dialog.innerHTML='<dialog aria-labelledby="exam-editor-title"><h2 id="exam-editor-title">'+(add?'Add exam subjects':'Create class exam')+'</h2><form data-exam-form="create">'+
   (add?'<p>'+esc(selected.name)+' · '+esc(selected.class_name)+'</p>':
   '<label>Exam name<input name="name" required maxlength="100" list="exam-name-options" placeholder="e.g. Midterm"></label><datalist id="exam-name-options"><option value="Midterm"><option value="Final"><option value="Summer Exam"></datalist>')+
   '<label>Class<select name="class_id" required'+(add?' disabled':'')+'>'+option('','Choose a class')+classes.map(c=>option(c.id,c.name)).join('')+'</select></label>'+
   '<div data-subject-choices></div><div class="row"><button class="action" type="submit" disabled>'+(add?'Add subjects':'Create draft exam')+'</button>'+button('cancel','Cancel')+'</div><p role="status" data-editor-message></p></form></dialog>';
  const d=dialog.querySelector('dialog'),form=d.querySelector('form'),classSelect=form.elements.class_id,choices=form.querySelector('[data-subject-choices]'),save=form.querySelector('[type=submit]');
  d.showModal();let generation=0;
  async function subjects(){
   const g=++generation,cls=classSelect.value;save.disabled=true;
   choices.textContent=cls?'Loading class subjects…':'Choose a class first.';
   if(!cls)return;
   try {
    const rows=await loadSubjects(cls);
    if(!live(n)||generation!==g||!d.open)return;
    const used=new Set(add?selected.papers.map(p=>p.subject_id):[]);
    choices.innerHTML=paperChoices(rows.filter(s=>!used.has(s.id)));
   } catch(e){if(live(n)&&generation===g)choices.textContent=errorText(e);}
  }
  classSelect.addEventListener('change',()=>void subjects());
  choices.addEventListener('change',e=>{
   if(e.target.name!=='subject')return;
   const field=form.elements['when-'+e.target.value];if(!field)return;
   field.disabled=!e.target.checked;field.required=e.target.checked;field.closest('label').hidden=!e.target.checked;
   save.disabled=!choices.querySelector('input:checked');
  });
  form.addEventListener('submit',async e=>{
   e.preventDefault();if(!live(n)||busy||save.disabled)return;
   const f=new FormData(form), papers=f.getAll('subject').map(subject_id=>({subject_id,scheduled_at:new Date(f.get('when-'+subject_id))}));
   if(!papers.length||papers.some(p=>!Number.isFinite(+p.scheduled_at)))return;
   busy=true;save.disabled=true;
   const msg=form.querySelector('[data-editor-message]');msg.textContent='Saving exam…';
   try{
    const id=await write(add?'add_papers':'create',{...(add?{group_id:selected.id}:{class_id:classSelect.value,name:f.get('name')}),papers:papers.map(p=>({...p,scheduled_at:p.scheduled_at.toISOString()}))});
    if(!active())return;
    closeEditor();if(!add)offset=0;
    await reload(id,add?'Subjects added. Results are still drafts.':'Exam saved. Results are still drafts.');
    if(!exams.some(x=>x.id===id))say('Exam saved. Find it in the list by its scheduled date.');
   }catch(e){if(active()){if(d.open)msg.textContent=errorText(e);else fail(e);}}
   finally{busy=false;save.disabled=false;}
  });
  if(add){classSelect.value=selected.class_id;await subjects();}
 }
 async function openPaper(paperId,at=0){
  const exam=selected,p=exam?.papers.find(x=>x.id===paperId);if(!p)return;
  const n=++sequence,panel=pane.querySelector('[data-exam-paper]');if(!panel)return;
  selectedPaper=p;markOffset=at;panel.innerHTML='<p role="status">Loading results…</p>';
  const writable=editable&&(!p.published||exam.legacy);
  const [marks,students]=await Promise.all([loadMarks(p.id,marksSize+1,at),writable?loadStudents(exam.class_id):[]]);
  if(!live(n))return;
  const names=new Map(students.map(x=>[x.id,x.display_name]));
  const shown=marks.slice(0,marksSize);
  panel.innerHTML='<section class="card"><h3>'+esc(p.subject)+' results</h3><p>'+esc(dateText(p.scheduled_at))+(p.published?' · Published':' · Draft')+'</p>'+
  (shown.length?'<div class="scroll"><table class="table"><thead><tr><th>Student</th><th>Score</th></tr></thead><tbody>'+shown.map(m=>'<tr><td>'+esc(m.student_name??names.get(m.student_id)??'Student')+'</td><td>'+esc(m.score_percent)+'%</td></tr>').join('')+'</tbody></table></div>':'<p class="empty">No results to show.</p>')+
  '<div class="row">'+(at?button('mark-prev','Previous results'):'')+(marks.length>marksSize?button('mark-next','More results'):'')+'</div>'+
  (writable&&students.length?'<form data-paper-command="save_mark"><h4>Record a mark</h4><label>Student<select name="student_id" required>'+option('','Choose a student')+students.map(s=>option(s.id,s.display_name)).join('')+'</select></label><label>Score (%)<input type="number" name="score_percent" min="0" max="100" step="0.01" required></label><button type="submit" class="action">Save mark</button></form>':'')+
  (editable&&!p.published&&(shown.length||exam.legacy)?'<form data-paper-command="publish"><label><input type="checkbox" required> Publish '+esc(p.subject)+' results for students and guardians</label><button type="submit" class="action">Publish results</button></form>':'')+
  '<p role="status" data-paper-status></p></section>';
  for(const f of panel.querySelectorAll('form'))f.addEventListener('submit',async e=>{
   e.preventDefault();if(!live(n)||busy)return;
   busy=true;const submit=f.querySelector('[type=submit]'), msg=panel.querySelector('[data-paper-status]');submit.disabled=true;
   const action=f.dataset.paperCommand;msg.textContent='Saving…';
   try{
    await write(action,{paper_id:p.id,...Object.fromEntries(new FormData(f))});
    if(!active())return;
    if(action==='publish')await reload(exam.id,'Results published for '+p.subject+'.');
    else say('Mark saved.');
    if(selected?.id===exam.id)await openPaper(p.id,at);
   }catch(error){if(active()){msg.textContent=errorText(error);fail(error);}}
   finally{busy=false;submit.disabled=false;}
  });
 }
 root.addEventListener('click',async e=>{
  const b=e.target.closest('button[data-exam-action]');if(!b||!active()||busy)return;
  say('');
  try{
   switch(b.dataset.examAction){
    case 'create':if(editable)await editor(false);break;
    case 'add':if(editable&&selected&&!selected.legacy)await editor(true);break;
    case 'cancel':sequence++;closeEditor();break;
    case 'open':sequence++;selected=exams.find(x=>x.id===b.dataset.id);if(selected)pane.innerHTML=paperListMarkup(selected,editable);break;
    case 'back':sequence++;drawList();break;
    case 'prev':offset=Math.max(0,offset-pageSize);await reload();break;
    case 'next':offset+=pageSize;await reload();break;
    case 'paper':await openPaper(b.dataset.id);break;
    case 'mark-prev':if(selectedPaper)await openPaper(selectedPaper.id,Math.max(0,markOffset-marksSize));break;
    case 'mark-next':if(selectedPaper)await openPaper(selectedPaper.id,markOffset+marksSize);break;
   }
  }catch(e){fail(e);}
 });
 try{await reload();}catch(e){fail(e);}
}
