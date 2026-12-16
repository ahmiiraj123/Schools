
const esc=x=>String(x??'').replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
const list=x=>Array.isArray(x)?x:[];
const opts=(rows,selected='')=>rows.map(([k,v])=>'<option value="'+esc(k)+'"'+(String(k)===String(selected)?' selected':'')+'>'+esc(v)+'</option>').join('');
const days=['Monday','Tuesday','Wednesday','Thursday','Friday','Saturday','Sunday'];
function parts(value,zone){
 const date=new Date(value);if(!Number.isFinite(+date))return {};
 const p=new Intl.DateTimeFormat('en-CA',{timeZone:zone,year:'numeric',month:'2-digit',day:'2-digit',hour:'2-digit',minute:'2-digit',second:'2-digit',hourCycle:'h23'}).formatToParts(date);
 const n=Object.fromEntries(p.map(t=>[t.type,t.value]));
 return {day:n.year+'-'+n.month+'-'+n.day,time:n.hour+':'+n.minute,utc:Date.parse(n.year+'-'+n.month+'-'+n.day+'T'+n.hour+':'+n.minute+':'+n.second+'Z')};
}
export function schoolTimeToIso(day,time,zone){
 if(!/^\d{4}-\d{2}-\d{2}$/.test(day??'')||!/^(?:[01]\d|2[0-3]):[0-5]\d$/.test(time??''))return null;
 const t=Date.parse(day+'T'+time+':00Z');if(!Number.isFinite(t))return null;
 const matches=new Set();
 for(const step of [-36,0,36]){
  const probe=t+step*3600000, v=t-(parts(probe,zone).utc-probe),p=parts(v,zone);
  if(p.day===day&&p.time===time)matches.add(v);
 }
 return matches.size===1?new Date([...matches][0]).toISOString():null;
}
const localDateLabel=day=>{const d=new Date(day+'T00:00:00Z');return Number.isFinite(+d)?d.toLocaleDateString(undefined,{timeZone:'UTC',weekday:'long',month:'short',day:'numeric'}):'Unknown day'};
export function groupTimetable(rows,zone='UTC',pattern=false){
 const classes=new Map();
 list(rows).forEach((row,index)=>{
  const classKey=row.class_id??row.class_name??'';
  if(!classes.has(classKey))classes.set(classKey,{name:row.class_name||'Class',branch:row.branch_name||'',days:new Map()});
  const c=classes.get(classKey), start=pattern?{day:String(row.weekday),time:String(row.starts??'').slice(0,5)}:parts(row.begins_at,zone);
  const end=pattern?String(row.ends??'').slice(0,5):parts(row.ends_at,zone).time;
  if(!start.day||!start.time)return;
  if(!c.days.has(start.day))c.days.set(start.day,[]);
  c.days.get(start.day).push({row,index,starts:start.time,ends:end??'—'});
 });
 return [...classes.values()].sort((a,b)=>a.name.localeCompare(b.name,undefined,{numeric:true})||a.branch.localeCompare(b.branch)).map(c=>({
  name:c.name,branch:c.branch,
  days:[...c.days].sort((a,b)=>a[0].localeCompare(b[0])).map(([id,periods])=>({label:pattern?(days[Number(id)-1]??'Day'):localDateLabel(id),id,periods:periods.sort((a,b)=>a.starts.localeCompare(b.starts)||a.index-b.index)}))
 }));
}
export function timetableMarkup(rows,{zone='UTC',pattern=false,editable=false}={}){
 const groups=groupTimetable(rows,zone,pattern);
 if(!groups.some(g=>g.days.length))return '<p class="empty">No periods to show.</p>';
 return '<div class="timetable-groups">'+groups.filter(g=>g.days.length).map(g=>'<section class="card ttable-class"><h2>'+esc(g.name)+(g.branch?'<small>'+esc(g.branch)+'</small>':'')+'</h2>'+
  g.days.map(d=>'<section class="ttable-day"><h3>'+esc(d.label)+'</h3><div class="scroll"><table class="table"><thead><tr>'+['Time','Subject','Teacher','Room',...(editable?['Edit']:[])].map(x=>'<th scope="col">'+x+'</th>').join('')+'</tr></thead><tbody>'+
   d.periods.map(p=>'<tr><td>'+esc(p.starts)+'–'+esc(p.ends)+'</td><td>'+esc(p.row.subject_name||'—')+'</td><td>'+esc(p.row.teacher_name||'—')+'</td><td>'+esc(p.row.room||'—')+'</td>'+
    (editable?'<td><button class="quiet" type="button" data-edit-period="'+p.index+'">Edit</button></td>':'')+'</tr>').join('')+'</tbody></table></div></section>').join('')+'</section>').join('')+'</div>';
}
const cell=v=>'"'+String(v??'').replace(/^[\t\r\n ]*[=+\-@]/,m=>"'"+m).replaceAll('"','""')+'"';
export function timetableCsv(rows,zone='UTC',pattern=false){
 const data=[['Class','Branch','Day','Starts','Ends','Subject','Teacher','Room']];
 for(const g of groupTimetable(rows,zone,pattern))for(const d of g.days)for(const p of d.periods)data.push([g.name,g.branch,pattern?d.label:d.id,p.starts,p.ends,p.row.subject_name,p.row.teacher_name,p.row.room]);
 return data.map(r=>r.map(cell).join(',')).join('\r\n');
}
function exportSchedule(type,rows,zone,pattern,label){
 if(!rows.length)return;
 if(type==='csv'){
  const url=URL.createObjectURL(new Blob(['\ufeff',timetableCsv(rows,zone,pattern)],{type:'text/csv;charset=utf-8;'}));
  const a=document.createElement('a');a.href=url;a.download=label+'.csv';document.body.append(a);a.click();a.remove();setTimeout(()=>URL.revokeObjectURL(url),1000);return;
 }
 const root=document.createElement('div');root.className='ttable-print';
 root.innerHTML='<h1>'+esc(label.replaceAll('-',' '))+'</h1><p>'+esc(zone)+'</p>'+timetableMarkup(rows,{zone,pattern});
 document.body.append(root);document.body.classList.add('ttable-printing');
 const clean=()=>{root.remove();document.body.classList.remove('ttable-printing');};
 window.addEventListener('afterprint',clean,{once:true});try{window.print()}catch(error){clean();throw error;}
}
const buttons=()=>'<div class="ttable-actions"><button type="button" class="quiet" data-tt-export="pdf">Print / Save PDF</button> <button type="button" class="quiet" data-tt-export="csv">Download CSV</button></div>';
function bindExports(root,rows,zone,pattern,label){for(const b of root.querySelectorAll('[data-tt-export]'))b.addEventListener('click',()=>exportSchedule(b.dataset.ttExport,rows,zone,pattern,label));}
export function mountPublishedTimetable(root,{call,active,label,errorText}){
 let seq=0;
 root.innerHTML='<section class="card"><div class="ttable-actions"><h2>Weekly timetable</h2><label>Week starting <input type="date" data-view-week></label></div><p class="muted" data-view-zone></p><div data-view-export></div></section><div data-view-periods></div>';
 const date=root.querySelector('[data-view-week]'), box=root.querySelector('[data-view-periods]'), exp=root.querySelector('[data-view-export]'), footer=root.querySelector('[data-view-zone]');
 const load=async()=>{
  const seqNo=++seq;exp.replaceChildren();box.innerHTML='<p role="status">Loading the week…</p>';
  try{
   const v=await call(date.value||null);if(!active()||seqNo!==seq)return;
   const zone=v.time_zone??'UTC', rows=list(v.slots);
   date.value=v.from;footer.textContent=v.from+' to '+v.through+' · '+zone;
   box.innerHTML=timetableMarkup(rows,{zone})+(rows.length===1601?'<p>Too many periods for one view. Choose a branch to narrow the timetable.</p>':'');
   if(rows.length){exp.innerHTML=buttons();bindExports(exp,rows,zone,false,label+'-'+v.from);}
  }catch(err){if(active()&&seqNo===seq)box.innerHTML='<p role="alert">'+esc(errorText(err))+'</p>';}
 };
 date.addEventListener('change',()=>void load());void load();return ()=>{seq++};
}
export function mountDraftWorkbench(root,{branches,initial,rpc,loadChoices,active,go,errorText}){
 let seq=0;
 if(!branches.length){root.innerHTML='<p class="empty">No branches found.</p>';return ()=>{};}
 root.innerHTML='<section class="card ttable-actions"><label>Branch <select data-draft-branch>'+opts(branches.map(x=>[x.id,x.name]),initial)+'</select></label><button type="button" class="quiet" data-generate-link>Create a draft</button></section><div data-workbench class="stack"></div>';
 const pick=root.querySelector('[data-draft-branch]'),body=root.querySelector('[data-workbench]');
 root.querySelector('[data-generate-link]').addEventListener('click',()=>{if(active())go('Create timetable',pick.value)});
 pick.addEventListener('change',()=>void render());
 async function render(note=''){
  const branch=pick.value,seqNo=++seq,live=()=>active()&&seq===seqNo&&pick.value===branch;
  const call=(a,rev=null,input={})=>rpc('schools_timetable_draft_checkout',{p_branch_id:branch,p_action:a,p_revision:rev,p_input:input});
  body.innerHTML='<p role="status">Loading timetable draft…</p>';
  try{
   const state=await call('read');if(!live())return;
   if(!state){body.innerHTML='<section class="card"><h2>No unpublished draft</h2><p>Use Create timetable to generate a draft for this branch.</p></section>';return;}
   const v=state.draft, rolling=state.mode==='rolling', zone=v.time_zone||'UTC', rows=list(rolling?v.pattern:v.slots);
   const missing=[...list(v.missing),...list(v.template_missing)];
   body.innerHTML='<section class="card"><h2>'+esc(rolling?'Rolling timetable draft':state.mode==='monthly'?'Monthly timetable draft':'Weekly timetable draft')+'</h2>'+
    '<p>'+esc(state.start)+' · '+esc(zone)+' · Unpublished</p>'+(note?'<p class="note" role="status">'+esc(note)+'</p>':'')+
    '<div class="ttable-actions"><button class="quiet" type="button" data-add-period>Add period</button>'+(rows.length?buttons():'')+'</div>'+
    '<div data-period-editor></div><p role="status" data-work-status></p></section>'+
    (rolling?'<h3>Repeating weekly pattern</h3>':'')+timetableMarkup(rows,{zone,pattern:rolling,editable:true})+
    (rolling?'<h3>Proposed dates this month</h3>'+timetableMarkup(v.slots,{zone}):'')+
    (missing.length?'<section class="card"><h3>Not placed by the generator</h3><ul>'+missing.map(x=>'<li>'+esc([x.class_name,x.subject_name,x.count,x.reason].filter(Boolean).join(' · '))+'</li>').join('')+'</ul></section>':'')+
    '<section class="card"><form data-draft-publish><label><input type="checkbox" name="approved" required> I reviewed these periods'+(rolling?' and want the pattern to repeat until stopped':'')+'.</label>'+
    '<button class="action" type="submit"'+(list(v.slots).length?'':' disabled')+'>Publish timetable</button></form></section>';
   if(rows.length)bindExports(body,rows,zone,rolling,'timetable-draft-'+state.start);
   let busy=false; const status=body.querySelector('[data-work-status]'), panel=body.querySelector('[data-period-editor]');
   async function save(entries){
    if(!live()||busy)return;busy=true;pick.disabled=true;status.textContent='Saving draft…';
    try{
     const updated=await call('save',state.revision,{entries,draft_id:state.draft_id});
     if(!live())return;
     if(!updated||updated.revision!==state.revision+1)throw Error('Draft not saved');
     await render('Draft saved. Nothing has been published.');
    }catch(error){if(live())status.textContent=errorText(error);}
    finally{if(active()){pick.disabled=false;busy=false;}}
   }
   let editorSeq=0;
   const edit=async index=>{
    if(!live()||busy)return;const seqEdit=++editorSeq;
    const r=rows[index]??null;panel.innerHTML='<p role="status">Loading editing options…</p>';
    try{
     const data=await loadChoices(branch);if(!live()||seqEdit!==editorSeq||busy)return;
     const classes=list(data.classes),permitted=list(data.plan?.config?.qualifications);
     const symbols=new Map(list(data.subjects).map(s=>[s.class_id+'/'+s.subject_id,s.subject_name]));
     const teacherNames=new Map(list(data.teachers).map(t=>[t.id,t.name]));
     const currentClass=r?.class_id??classes[0]?.id;
     const day=r&&!rolling?parts(r.begins_at,zone).day:state.start, starts=(rolling?r?.starts:parts(r?.begins_at,zone).time)??'09:00', ends=(rolling?r?.ends:parts(r?.ends_at,zone).time)??'09:45';
     panel.innerHTML='<form data-edit-draft-form><h3>'+(r?'Edit period':'Add period')+'</h3><div class="planner-fields">'+
      '<label>Class<select name="class_id" required>'+opts(classes.map(c=>[c.id,c.name]),currentClass)+'</select></label>'+
      '<label>Subject<select name="subject_id" required></select></label><label>Teacher<select name="teacher_user_id" required></select></label>'+
      '<label>Room<select name="room" required>'+opts(list(data.rooms).filter(x=>x.available).map(x=>[x.room_key,x.label]),r?.room)+'</select></label>'+
      (rolling?'<label>Weekday<select name="weekday" required>'+opts(days.map((d,i)=>[i+1,d]),r?.weekday??1)+'</select></label>':
       '<label>Date<input name="day" type="date" required value="'+esc(day)+'"></label>')+
      '<label>Starts<input name="starts" type="time" required value="'+esc(String(starts).slice(0,5))+'"></label><label>Ends<input name="ends" type="time" required value="'+esc(String(ends).slice(0,5))+'"></label></div>'+
      '<div class="ttable-actions"><button class="action" type="submit">Save period</button>'+
      (r?'<button class="quiet" type="button" data-remove-period>Remove from draft</button>':'')+
      '<button class="quiet" type="button" data-close-edit>Cancel</button></div><p role="status" data-edit-message></p></form>';
     const form=panel.querySelector('form'),fields=form.elements,message=form.querySelector('[data-edit-message]');
     function fillTeachers(wanted=''){
      const choices=permitted.filter(q=>q.class_id===fields.class_id.value&&q.subject_id===fields.subject_id.value&&teacherNames.has(q.teacher_user_id));
      fields.teacher_user_id.innerHTML=opts(choices.map(q=>[q.teacher_user_id,teacherNames.get(q.teacher_user_id)]),wanted);
     }
     function fillSubjects(wanted='',teacher=''){
      const choices=list(data.subjects).filter(q=>q.class_id===fields.class_id.value);
      fields.subject_id.innerHTML=opts(choices.map(q=>[q.subject_id,symbols.get(q.class_id+'/'+q.subject_id)]),wanted);fillTeachers(teacher);
     }
     fillSubjects(r?.subject_id,r?.teacher_user_id);
     fields.class_id.addEventListener('change',()=>fillSubjects());
     fields.subject_id.addEventListener('change',()=>fillTeachers());
     form.querySelector('[data-close-edit]').addEventListener('click',()=>{editorSeq++;panel.replaceChildren()});
     form.querySelector('[data-remove-period]')?.addEventListener('click',()=>void save(rows.filter((_,i)=>i!==index)));
     form.addEventListener('submit',async e=>{
      e.preventDefault();if(!live()||busy)return;
      const formData=new FormData(form), a=Object.fromEntries(formData), entry={class_id:a.class_id,subject_id:a.subject_id,teacher_user_id:a.teacher_user_id,room:a.room};
      if(rolling)Object.assign(entry,{weekday:Number(a.weekday),starts:a.starts,ends:a.ends});
      else Object.assign(entry,{begins_at:schoolTimeToIso(a.day,a.starts,zone),ends_at:schoolTimeToIso(a.day,a.ends,zone)});
      if((!rolling&&(!entry.begins_at||!entry.ends_at))||a.starts>=a.ends){message.textContent='Choose valid school times with the end after the start.';return;}
      const next=rows.slice();if(r)next[index]=entry;else next.push(entry);await save(next);
     });
    }catch(error){if(live()&&seqEdit===editorSeq)panel.innerHTML='<p role="alert">'+esc(errorText(error))+'</p>';}
   };
   for(const b of body.querySelectorAll('[data-edit-period]'))b.addEventListener('click',()=>{void edit(Number(b.dataset.editPeriod));panel.scrollIntoView({block:'nearest'});});
   body.querySelector('[data-add-period]').addEventListener('click',()=>{void edit(rows.length);panel.scrollIntoView({block:'nearest'});});
   const publish=body.querySelector('[data-draft-publish]');
   publish.addEventListener('submit',async e=>{
    e.preventDefault();if(!live()||busy||!publish.elements.approved.checked)return;
    const button=publish.querySelector('button');busy=true;button.disabled=true;pick.disabled=true;status.textContent='Checking and publishing…';
    try{
     const verified=await call('publish',state.revision,{draft_id:state.draft_id});if(!live())return;
     if(!Number.isInteger(verified?.published)||verified.published<1)throw Error('No periods published');
     body.innerHTML='<section class="card"><h2>Timetable published</h2><p>'+esc(verified.published)+' periods saved.'+(verified.rolling?' Rolling monthly is active.':'')+'</p><button class="quiet" data-open-published>Open timetable</button></section>';
     body.querySelector('[data-open-published]').addEventListener('click',()=>{if(live())go('Timetable',branch);});
    }catch(err){if(live()){status.textContent=errorText(err);button.disabled=false;}}
    finally{if(active()){busy=false;pick.disabled=false;}}
   });
  }catch(err){if(live())body.innerHTML='<p role="alert">'+esc(errorText(err))+'</p>';}
 }
 void render();return ()=>{seq++;};
}
