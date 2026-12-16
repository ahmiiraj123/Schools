const esc=x=>String(x??'').replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
const array=x=>Array.isArray(x)?x:[];
const option=(id,label)=>'<option value="'+esc(id)+'">'+esc(label)+'</option>';
const dateText=(value,zone)=>{const d=new Date(value);return Number.isFinite(+d)?new Intl.DateTimeFormat(undefined,{
 timeZone:zone||undefined,year:'numeric',month:'short',day:'numeric',hour:'numeric',minute:'2-digit',timeZoneName:'short'
}).format(d):'Not scheduled';};
const pageSize=30, marksSize=50;
const button=(key,label,id='')=>'<button type="button" class="quiet" data-exam-action="'+key+'" data-id="'+esc(id)+'">'+label+'</button>';
const badge=t=>'<span class="badge">'+t+'</span>';
export function examListMarkup(exams,{view='latest',firstPage=true}={}){
 const empty={latest:'No exams to show.',upcoming:'No published upcoming or ongoing exams.',results:'No published results to show.',review:'No results waiting for owner approval.'};
 return exams.length?exams.map((e,i)=>'<article class="card"><div class="row"><div>'+
 (view==='results'&&firstPage&&i===0?badge('Latest result'):view==='upcoming'?badge(e.phase==='ongoing'?'Ongoing':'Upcoming'):'')+
 '<h2>'+esc(e.name)+'</h2><p class="muted">'+esc(e.class_name)+' · '+array(e.papers).length+' subject'+(array(e.papers).length===1?'':'s')+
 (view!=='latest'&&e.sort_at?' · '+esc(dateText(e.sort_at,e.time_zone)):'')+
 '</p></div>'+button('open',view==='upcoming'?'View dates':view==='results'?'View results':view==='review'?'Review results':'Open exam',e.id)+'</div></article>').join(''):'<p class="empty">'+empty[view]+'</p>';
}
function paperStatus(p){return p.published?'Published':p.review_state==='pending'?'Awaiting owner approval':'Draft';}
function paperListMarkup(exam,editable,view){
 const manage=editable&&view==='latest';
 const cols=view==='upcoming'?'<th>Subject</th><th>Scheduled</th>':view==='results'||view==='review'?'<th>Subject</th><th>Exam date</th><th></th>':
  '<th>Subject</th><th>Scheduled</th><th>Exam dates</th><th>Results</th><th></th>';
 return '<section class="card"><div class="row">'+button('back','Back to exams')+
  (manage&&!exam.legacy?button('add','Add subjects'):'')+'</div><h2>'+esc(exam.name)+'</h2><p>'+esc(exam.class_name)+'</p>'+
  (manage&&exam.has_unpublished_dates?'<form data-publish-dates><p class="muted">Publish future and ongoing exam dates without releasing any marks.</p>'+
   '<button type="submit" class="action">Publish exam dates</button></form>':'')+
  '<div class="scroll"><table class="table"><thead><tr>'+cols+'</tr></thead><tbody>'+
  array(exam.papers).map(p=>'<tr><td>'+esc(p.subject)+'</td><td>'+esc(dateText(p.scheduled_at,exam.time_zone))+'</td>'+
   (view==='latest'?'<td>'+(p.schedule_published?'Published':'Draft')+'</td><td>'+paperStatus(p)+'</td>':'')+
   (view==='upcoming'?'':'<td>'+button('paper',view==='review'?'Review marks':view==='latest'&&!p.published&&p.review_state!=='pending'&&(manage||p.teacher_can_mark)?'Record marks':'View results',p.id)+'</td>')+'</tr>').join('')+
  '</tbody></table></div></section><div data-exam-paper></div>';
}
function paperChoices(subjects){
 if(!subjects.length)return '<p class="empty">No more subjects are assigned to this class.</p>';
 return '<fieldset><legend>Subjects and dates (your local time)</legend>'+subjects.map(s=>'<div class="row"><label><input type="checkbox" name="subject" value="'+esc(s.id)+'"> '+esc(s.name)+'</label><label data-paper-time hidden>'+esc(s.name)+' date and time<input type="datetime-local" name="when-'+esc(s.id)+'" disabled></label></div>').join('')+'</fieldset>';
}
export async function mountSchoolExams(root,{active,editable,teacher,owner,read,write,publishDates,review,loadClasses,loadSubjects,loadMarks,loadStudents,errorText}){
 let exams=[],selected=null,selectedPaper=null,offset=0,markOffset=0,sequence=0,busy=false,more=false;
 let view=editable||teacher?'latest':'upcoming';
 const views=[...(editable||teacher?['latest']:[]),'upcoming',...(owner?['review']:[]),'results'];
 const labels={latest:'Latest Exams',upcoming:'Upcoming & Ongoing',review:'Awaiting Approval',results:'Results'};
 const live=n=>active()&&sequence===n;
 root.innerHTML='<div class="row" role="group" aria-label="Exam sections" data-exam-views></div><div data-exam-list></div><div data-exam-dialog></div><p role="status" data-exam-status></p>';
 const tabs=root.querySelector('[data-exam-views]');
 const drawTabs=()=>{tabs.innerHTML=views.map(v=>'<button type="button" class="quiet" data-exam-action="view" data-id="'+v+'" aria-pressed="'+(v===view)+'">'+labels[v]+'</button>').join('');};
 drawTabs();
 const pane=root.querySelector('[data-exam-list]'),dialog=root.querySelector('[data-exam-dialog]'),status=root.querySelector('[data-exam-status]');
 const say=t=>{if(active())status.textContent=t??'';};
 const fail=e=>say(errorText(e));
 function drawList(){
  selected=selectedPaper=null;
  drawTabs();
  pane.innerHTML='<h2>'+labels[view]+'</h2>'+(editable&&view==='latest'?'<div class="row">'+button('create','Create exam')+'</div>':'')+examListMarkup(exams,{view,firstPage:offset===0})+
   '<div class="row">'+(offset?button('prev','Previous'):'')+(more?button('next','Next'):'')+'</div>';
 }
 async function reload(wanted=null,notice=null){
  const n=++sequence;
  const rows=await read(view,pageSize+1,offset);
  if(!live(n))return;
  if(!Array.isArray(rows))throw Error('Exams are unavailable');
  exams=rows.slice(0,pageSize);more=rows.length>pageSize;
  selected=wanted?exams.find(e=>e.id===wanted)??null:null;
  if(selected)drawExam();else drawList();
  if(notice)say(notice);
 }
 function drawExam(){
  pane.innerHTML=paperListMarkup(selected,editable,view);
  const form=pane.querySelector('[data-publish-dates]');
  form?.addEventListener('submit',async e=>{
   e.preventDefault();if(!selected||!active()||busy||!editable||view!=='latest')return;
   const id=selected.id,legacy=selected.legacy,submit=form.querySelector('button');
   busy=true;submit.disabled=true;say('Publishing exam dates…');
   try{
    const count=await publishDates(id,legacy);
    if(!active())return;
    if(!Number.isInteger(count))throw Error('Date publication could not be confirmed.');
    await reload(id,count?('Published '+count+' subject date'+(count===1?'':'s')+'. No marks were published.'):'No unpublished upcoming dates remain.');
   }catch(error){if(active())fail(error);}
   finally{busy=false;submit.disabled=false;}
  });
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
  const teacherEntry=teacher&&view==='latest'&&p.teacher_can_mark===true;
  const canReview=owner&&(view==='latest'||view==='review')&&p.review_state==='pending';
  const writable=view==='latest'&&p.review_state!=='pending'&&p.review_state!=='approved'&&
   (teacherEntry&&!p.published||editable&&(!p.published||exam.legacy));
  const canPublish=editable&&view==='latest'&&!p.published&&!p.review_state;
  const canSubmit=teacherEntry&&!p.published&&p.review_state!=='pending';
  const [marks,students]=await Promise.all([loadMarks(p.id,marksSize+1,at),writable?loadStudents(exam.class_id):[]]);
  if(!live(n))return;
  const names=new Map(students.map(x=>[x.id,x.display_name]));
  const shown=marks.slice(0,marksSize);
  panel.innerHTML='<section class="card"><h3>'+esc(p.subject)+' results</h3><p>'+esc(dateText(p.scheduled_at,exam.time_zone))+(' · '+paperStatus(p))+'</p>'+
  (shown.length?'<div class="scroll"><table class="table"><thead><tr><th>Student</th><th>Score</th></tr></thead><tbody>'+shown.map(m=>'<tr><td>'+esc(m.student_name??names.get(m.student_id)??'Student')+'</td><td>'+esc(m.score_percent)+'%</td></tr>').join('')+'</tbody></table></div>':'<p class="empty">No results to show.</p>')+
  '<div class="row">'+(at?button('mark-prev','Previous results'):'')+(marks.length>marksSize?button('mark-next','More results'):'')+'</div>'+
  (writable&&students.length?'<form data-paper-command="save_mark"><h4>Record a mark</h4><label>Student<select name="student_id" required>'+option('','Choose a student')+students.map(s=>option(s.id,s.display_name)).join('')+'</select></label><label>Score (%)<input type="number" name="score_percent" min="0" max="100" step="0.01" required></label><button type="submit" class="action">Save mark</button></form>':'')+
  (canPublish&&(shown.length||exam.legacy)?'<form data-paper-command="publish"><label><input type="checkbox" required> Publish '+esc(p.subject)+' results for students and guardians</label><button type="submit" class="action">Publish results</button></form>':'')+
  (canSubmit&&shown.length?'<form data-paper-command="submit"><p>Marks stay private until the school owner approves them.</p><button type="submit" class="action">Submit for approval</button></form>':'')+
  (canReview?'<form data-paper-command="approve"><label><input type="checkbox" required> Release '+esc(p.subject)+' results to students and guardians</label><button type="submit" class="action">Approve &amp; publish</button></form>'+
   '<form data-paper-command="return"><button type="submit" class="quiet">Return for corrections</button></form>':'')+
  '<p role="status" data-paper-status></p></section>';
  for(const f of panel.querySelectorAll('form'))f.addEventListener('submit',async e=>{
   e.preventDefault();if(!live(n)||busy)return;
   busy=true;const submit=f.querySelector('[type=submit]'), msg=panel.querySelector('[data-paper-status]');submit.disabled=true;
   const action=f.dataset.paperCommand;msg.textContent='Saving…';
   try{
    const data=Object.fromEntries(new FormData(f));
    if(action==='save_mark'&&!teacherEntry||action==='publish')await write(action,{paper_id:p.id,...data});
    else await review(p.id,action,data);
    if(!active())return;
    if(action==='publish'||action==='approve')await reload(exam.id,'Results published for '+p.subject+'.');
    else if(action==='submit')await reload(exam.id,'Submitted for owner approval. The results are not published.');
    else if(action==='return')await reload(exam.id,'Returned for corrections. The results are not published.');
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
    case 'view':if(views.includes(b.dataset.id)&&view!==b.dataset.id){view=b.dataset.id;offset=0;drawTabs();pane.innerHTML='<p role="status">Loading exams…</p>';await reload();}break;
    case 'create':if(editable&&view==='latest')await editor(false);break;
    case 'add':if(editable&&selected&&!selected.legacy)await editor(true);break;
    case 'cancel':sequence++;closeEditor();break;
    case 'open':sequence++;selected=exams.find(x=>x.id===b.dataset.id);if(selected)drawExam();break;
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
