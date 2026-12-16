const esc=x=>String(x??'').replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
const array=x=>Array.isArray(x)?x:[];
const option=(id,label)=>'<option value="'+esc(id)+'">'+esc(label)+'</option>';
const dateText=(value,zone)=>{const d=new Date(value);return Number.isFinite(+d)?new Intl.DateTimeFormat(undefined,{
 timeZone:zone||undefined,year:'numeric',month:'short',day:'numeric',hour:'numeric',minute:'2-digit',timeZoneName:'short'
}).format(d):'Not scheduled';};
const pageSize=30, marksSize=50;
const button=(key,label,id='')=>'<button type="button" class="quiet" data-exam-action="'+key+'" data-id="'+esc(id)+'">'+label+'</button>';
const badge=t=>'<span class="badge">'+t+'</span>';
const sectionTitles={latest:'Latest exams',upcoming:'Upcoming & ongoing',work:'Enter & publish results',review:'Waiting approval',published:'Published results'};
const feedView=view=>({work:'latest',published:'results'}[view]??view);
const navButton=(action,id,title,selected)=>'<button type="button" class="quiet" data-exam-action="'+action+'" data-id="'+id+'" aria-pressed="'+String(selected)+'">'+esc(title)+'</button>';
export function examNavigationMarkup({panel='exams',view='upcoming',editable=false,teacher=false,owner=false}={}){
 const choices=panel==='exams'?[...(editable||teacher?['latest']:[]),'upcoming']:[...(editable||teacher?['work']:[]),...(owner?['review']:[]),'published'];
 return {choices,
  primary:navButton('panel','exams','Exams',panel==='exams')+navButton('panel','results','Results',panel==='results'),
  secondary:choices.length>1?choices.map(v=>navButton('view',v,sectionTitles[v],v===view)).join(''):''};
}
export function examCorrectionChanges(fields,rows){
 const changes=[];
 for(const row of rows){
  const value=String(fields['score-'+row.student_id]??'').trim();if(!value)continue;
  if(!/^(?:100(?:\.0{1,2})?|[0-9]{1,2}(?:\.\d{1,2})?)$/.test(value)||Number(value)>100)return null;
  if(Number(value)!==Number(row.score_percent))changes.push({student_id:row.student_id,score_percent:Number(value)});
 }
 return changes;
}
export function examListMarkup(exams,{view='latest',firstPage=true}={}){
 const empty={latest:'No exams to show.',upcoming:'No published upcoming or ongoing exams.',results:'No published results to show.',review:'No results waiting for owner approval.',work:'No exam papers available for marks entry.'};
 return exams.length?exams.map((e,i)=>{
 const dates=array(e.papers).map(p=>p.scheduled_at).filter(x=>x&&Number.isFinite(Date.parse(x))).sort((a,b)=>Date.parse(a)-Date.parse(b));
 const pending=array(e.papers).filter(p=>p.review_state==='pending'||p.correction_state==='pending').length;
 return '<article class="card exam-list-card"><div class="row between"><div>'+
 (view==='results'&&firstPage&&i===0?badge('Latest result'):view==='upcoming'?badge(e.phase==='ongoing'?'Ongoing':'Upcoming'):'')+
 '<h3>'+esc(e.name)+'</h3><p class="muted">'+esc(e.class_name)+' · '+array(e.papers).length+' subject'+(array(e.papers).length===1?'':'s')+
 (view==='latest'&&dates.length?' · First paper '+esc(dateText(dates[0],e.time_zone)):view!=='latest'&&view!=='work'&&e.sort_at?' · '+esc(dateText(e.sort_at,e.time_zone)):'')+
 '</p>'+(['work','review'].includes(view)&&pending?badge(pending+' waiting approval'):'')+'</div>'+button('open',view==='upcoming'?'View dates':view==='results'?'View results':view==='review'?'Review results':view==='work'?'Open marks':'Open exam',e.id)+'</div></article>';}).join(''):'<p class="empty">'+empty[view]+'</p>';
}
function paperStatus(p){return p.correction_state==='pending'?'Correction waiting approval':p.published?'Published':p.review_state==='pending'?'Awaiting owner approval':'Draft';}
function paperListMarkup(exam,editable,view){
 const dates=['latest','upcoming'].includes(view),manage=editable&&view==='latest';
 const cols=dates?'<th>Subject</th><th>Scheduled</th><th>Exam dates</th>':'<th>Subject</th><th>Exam date</th><th>Status</th><th></th>';
 return '<section class="card exam-detail"><div class="row">'+button('back',dates?'Back to exams':'Back to results')+
  (manage&&!exam.legacy?button('add','Add subjects'):'')+'</div><h2>'+esc(exam.name)+'</h2><p>'+esc(exam.class_name)+'</p>'+
  (manage&&exam.has_unpublished_dates?'<form data-publish-dates><p class="muted">Publish future and ongoing exam dates without releasing any marks.</p>'+
   '<button type="submit" class="action">Publish exam dates</button></form>':'')+
  '<div class="scroll"><table class="table"><thead><tr>'+cols+'</tr></thead><tbody>'+
  array(exam.papers).map(p=>'<tr><td>'+esc(p.subject)+'</td><td>'+esc(dateText(p.scheduled_at,exam.time_zone))+'</td>'+
   (dates?'<td>'+(p.schedule_published?'Published':'Draft')+'</td>':'<td>'+paperStatus(p)+'</td><td>'+button('paper',
    view==='review'?(p.correction_state==='pending'?'Review correction':'Review marks'):
    view==='work'&&p.published&&p.teacher_can_mark?'View or correct marks':
    view==='work'&&!p.published&&p.review_state!=='pending'&&(editable||p.teacher_can_mark)?'Record marks':'View results',p.id)+'</td>')+'</tr>').join('')+
  '</tbody></table></div></section><div data-exam-paper></div>';
}
function paperChoices(subjects){
 if(!subjects.length)return '<p class="empty">No more subjects are assigned to this class.</p>';
 return '<fieldset><legend>Subjects and dates (your local time)</legend>'+subjects.map(s=>'<div class="row"><label><input type="checkbox" name="subject" value="'+esc(s.id)+'"> '+esc(s.name)+'</label><label data-paper-time hidden>'+esc(s.name)+' date and time<input type="datetime-local" name="when-'+esc(s.id)+'" disabled></label></div>').join('')+'</fieldset>';
}
export async function mountSchoolExams(root,{active,editable,teacher,owner,read,write,publishDates,review,loadClasses,loadSubjects,loadMarks,loadStudents,correction,errorText}){
 let exams=[],selected=null,selectedPaper=null,offset=0,markOffset=0,sequence=0,busy=false,more=false;
 let panelName='exams',view=editable||teacher?'latest':'upcoming';
 const live=n=>active()&&sequence===n;
 root.classList.add('school-exam-workspace');
 root.innerHTML='<div class="exam-primary" role="group" aria-label="Main exam panels" data-exam-panels></div><div class="exam-secondary" role="group" aria-label="Sections in this panel" data-exam-views></div><div data-exam-list></div><div data-exam-dialog></div><p role="status" data-exam-status></p>';
 const tabs=root.querySelector('[data-exam-views]'),primary=root.querySelector('[data-exam-panels]');
 const drawTabs=()=>{const nav=examNavigationMarkup({panel:panelName,view,editable,teacher,owner});primary.innerHTML=nav.primary;tabs.innerHTML=nav.secondary;tabs.hidden=!nav.secondary;};
 drawTabs();
 const pane=root.querySelector('[data-exam-list]'),dialog=root.querySelector('[data-exam-dialog]'),status=root.querySelector('[data-exam-status]');
 const say=t=>{if(active())status.textContent=t??'';};
 const fail=e=>say(errorText(e));
 function drawList(){
  selected=selectedPaper=null;
  drawTabs();
  pane.innerHTML='<header class="exam-worklist-head"><div><h2>'+esc(sectionTitles[view])+'</h2><p class="muted">'+
   (panelName==='exams'?'Review schedules and publish exam dates.':view==='review'?'Approve submitted marks or corrections.':view==='work'?'Record marks for each exam subject.':'Only published marks are shown here.')+
   '</p></div>'+(editable&&view==='latest'?button('create','Create exam'):'')+'</header><div class="exam-card-grid">'+examListMarkup(exams,{view:view==='published'?'results':view,firstPage:offset===0})+'</div>'+
   '<div class="row">'+(offset?button('prev','Previous'):'')+(more?button('next','Next'):'')+'</div>';
 }
 async function reload(wanted=null,notice=null){
  const n=++sequence;
  const rows=await read(feedView(view),pageSize+1,offset);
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
  const teacherEntry=teacher&&view==='work'&&p.teacher_can_mark===true;
  const canReview=owner&&(view==='work'||view==='review')&&!p.published&&p.review_state==='pending';
  const writable=view==='work'&&!p.published&&p.review_state!=='pending'&&p.review_state!=='approved'&&(teacherEntry||editable);
  const canPublish=editable&&view==='work'&&!p.published&&!p.review_state;
  const canSubmit=teacherEntry&&!p.published&&p.review_state!=='pending';
  const pending=p.published&&p.correction_state==='pending'&&(owner||teacherEntry);
  const canCorrect=teacherEntry&&p.published&&!pending;
  const [marks,students,request]=await Promise.all([loadMarks(p.id,marksSize+1,at),writable?loadStudents(exam.class_id):[],pending?correction(p.id,'read',{}):null]);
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
  (canCorrect&&shown.length?'<form data-paper-command="correction_submit" class="exam-correction"><h4>Correct published marks</h4>'+
   '<p>Enter only the scores you want to change. Students keep their current results until the owner approves the correction.</p>'+
   '<div class="exam-correction-grid">'+shown.map(m=>'<label>'+esc(m.student_name??'Student')+' · currently '+esc(m.score_percent)+'%<input type="number" min="0" max="100" step="0.01" name="score-'+esc(m.student_id)+'" placeholder="No change"></label>').join('')+'</div>'+
   '<label>Reason for correction<textarea name="reason" required maxlength="500" rows="3"></textarea></label><button type="submit" class="action">Submit correction for approval</button></form>':'')+
  (request?.id?'<section class="exam-correction"><h4>Correction waiting approval</h4><p><strong>Reason:</strong> '+esc(request.reason)+'</p>'+
   '<ul>'+array(request.changes).map(m=>'<li>'+esc(m.student_name??'Student')+': '+esc(m.previous_score_percent)+'% → '+esc(m.score_percent)+'%</li>').join('')+'</ul>'+
   (owner?'<form data-paper-command="correction_approve"><label><input type="checkbox" required> Publish these corrected marks to students and guardians</label><button type="submit" class="action">Approve &amp; publish correction</button></form>'+
   '<form data-paper-command="correction_return"><button type="submit" class="quiet">Return correction</button></form>':'')+'</section>':'')+
  '<p role="status" data-paper-status></p></section>';
  for(const f of panel.querySelectorAll('form'))f.addEventListener('submit',async e=>{
   e.preventDefault();if(!live(n)||busy)return;
   busy=true;const submit=f.querySelector('[type=submit]'), msg=panel.querySelector('[data-paper-status]');submit.disabled=true;
   const action=f.dataset.paperCommand;msg.textContent='Saving…';
   try{
    const data=Object.fromEntries(new FormData(f));
    if(action==='correction_submit'){
     const reason=String(data.reason??'').trim(),changes=examCorrectionChanges(data,shown);
     if(!canCorrect||!reason||reason.length>500||!changes?.length){msg.textContent='Enter a reason and at least one changed score from 0 to 100.';return;}
     await correction(p.id,'submit',{reason,changes});
     await reload(exam.id,'Correction submitted. The currently published result has not changed.');
    }else if(action==='correction_approve'||action==='correction_return'){
     if(!owner||!request?.id)throw Error('Correction is not available.');
     await correction(p.id,action==='correction_approve'?'approve':'return',{correction_id:request.id});
     await reload(exam.id,action==='correction_approve'?'Corrected results published.':'Correction returned. Published results did not change.');
    }else{
    if(action==='save_mark'&&!teacherEntry||action==='publish')await write(action,{paper_id:p.id,...data});
    else await review(p.id,action,data);
    if(!active())return;
    if(action==='publish'||action==='approve')await reload(exam.id,'Results published for '+p.subject+'.');
    else if(action==='submit')await reload(exam.id,'Submitted for owner approval. The results are not published.');
    else if(action==='return')await reload(exam.id,'Returned for corrections. The results are not published.');
    else say('Mark saved.');
    }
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
    case 'panel':if(['exams','results'].includes(b.dataset.id)&&panelName!==b.dataset.id){
     panelName=b.dataset.id;view=panelName==='exams'?(editable||teacher?'latest':'upcoming'):(editable||teacher?'work':'published');
     offset=0;drawTabs();pane.innerHTML='<p role="status">Loading…</p>';await reload();
    }break;
    case 'view':if(examNavigationMarkup({panel:panelName,view,editable,teacher,owner}).choices.includes(b.dataset.id)&&view!==b.dataset.id){
     view=b.dataset.id;offset=0;drawTabs();pane.innerHTML='<p role="status">Loading…</p>';await reload();
    }break;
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
