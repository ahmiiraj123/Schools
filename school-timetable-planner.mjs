
const esc=x=>String(x??'').replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
const iso=n=>n.toISOString().slice(0,10);
const DAYS=['Mon','Tue','Wed','Thu','Fri','Sat','Sun'];
const list=x=>Array.isArray(x)?x:[];
const choice=(value,name)=>'<option value="'+esc(value)+'">'+esc(name)+'</option>';
const key=(c,s,t='')=>[c,s,t].join('/');
const clock=(value,zone)=>{try{return new Intl.DateTimeFormat(undefined,{timeZone:zone,weekday:'short',day:'numeric',month:'short',hour:'numeric',minute:'2-digit',timeZoneName:'short'}).format(new Date(value))}catch{return '—'}};
const table=(header,rows)=>'<div class="scroll"><table class="table"><thead><tr>'+header.map(v=>'<th scope="col">'+esc(v)+'</th>').join('')+'</tr></thead><tbody>'+rows.map(r=>'<tr>'+r.map(v=>'<td>'+esc(v)+'</td>').join('')+'</tr>').join('')+'</tbody></table></div>';
function schoolMonday(zone,now=new Date()){
 const parts=new Intl.DateTimeFormat('en-CA',{timeZone:zone,year:'numeric',month:'2-digit',day:'2-digit'}).formatToParts(now);
 const p=Object.fromEntries(parts.map(x=>[x.type,x.value]));
 const date=new Date(p.year+'-'+p.month+'-'+p.day+'T00:00:00Z');
 date.setUTCDate(date.getUTCDate()-(date.getUTCDay()+6)%7);
 return iso(date);
}
export function planSettingsMarkup(data){
 const cfg=data.plan.config??{},days=new Set(cfg.days??[1,2,3,4,5]),times=(v,f)=>esc(v??f);
 const requirements=new Map(list(cfg.requirements).map(r=>[key(r.class_id,r.subject_id),r.periods]));
 const qualifications=new Set(list(data.plan.config?cfg.qualifications:data.seedQualifications).map(r=>key(r.class_id,r.subject_id,r.teacher_user_id)));
 const classes=list(data.classes).map(c=>({...c,subjects:list(data.subjects).filter(x=>x.class_id===c.id&&x.subject_name)}));
 const hourFields='<div class="planner-fields"><label>Day starts<input type="time" name="start" required value="'+times(cfg.start,'09:00')+'"></label>'+
  '<label>Day ends<input type="time" name="end" required value="'+times(cfg.end,'15:00')+'"></label>'+
  '<label>Period length (minutes)<input type="number" name="minutes" min="15" max="180" required value="'+times(cfg.minutes,45)+'"></label>'+
  '<label>Break starts<input type="time" name="break_start" value="'+times(cfg.break_start,'')+'"></label>'+
  '<label>Break ends<input type="time" name="break_end" value="'+times(cfg.break_end,'')+'"></label></div>';
 return '<form data-save-planner><section class="card"><h2>School hours and break</h2><p class="muted">Times are in '+esc(data.plan.time_zone)+'. Leave both break fields empty if there is no fixed break.</p>'+hourFields+
  '<fieldset><legend>Teaching days</legend><div class="planner-days">'+DAYS.map((day,i)=>'<label><input type="checkbox" name="day" value="'+(i+1)+'"'+(days.has(i+1)?' checked':'')+'> '+day+'</label>').join('')+'</div></fieldset></section>'+
  '<section class="card"><h2>Weekly periods per class</h2><p class="muted">Set the number of periods for each subject. Leave a subject at zero to skip it. The planner uses the class room from Classes.</p>'+
  (classes.length?classes.map(c=>'<details><summary>'+esc(c.name)+' · '+esc(c.room_number||'Room not set')+'</summary>'+
   (c.subjects.length?'<div class="planner-fields">'+c.subjects.map(s=>'<label>'+esc(s.subject_name)+'<input type="number" min="0" max="15" data-weekly-period data-class="'+esc(c.id)+'" data-subject="'+esc(s.subject_id)+'" value="'+esc(requirements.get(key(c.id,s.subject_id))??0)+'"></label>').join('')+'</div>':'<p class="muted">Assign subjects to this class first.</p>')+'</details>').join(''):'<p class="muted">No classes in this branch.</p>')+'</section>'+
  '<section class="card"><h2>Teacher qualifications</h2><p class="muted">Open a teacher, then a class, and tick the subjects that teacher can teach in that class.</p>'+
  (data.teachers.length?data.teachers.map((t,i)=>'<details><summary>'+esc(t.name||'Teacher '+(i+1))+'</summary>'+
   (classes.some(c=>c.subjects.length)?classes.filter(c=>c.subjects.length).map(c=>'<details class="planner-grade"><summary>'+esc(c.name)+'</summary><div class="planner-days">'+c.subjects.map(s=>'<label><input type="checkbox" data-qualification data-teacher="'+esc(t.id)+'" data-class="'+esc(c.id)+'" data-subject="'+esc(s.subject_id)+'"'+(qualifications.has(key(c.id,s.subject_id,t.id))?' checked':'')+'> '+esc(s.subject_name)+'</label>').join('')+'</div></details>').join(''):'<p class="muted">No class subjects to assign yet.</p>')+'</details>').join(''):'<p class="muted">No active teachers. Add a teacher in Staff access first.</p>')+'</section>'+
  '<div class="planner-save"><button type="submit" class="action">Save timetable settings</button><p role="status" data-planner-message></p></div></form>';
}
function configFromForm(form){
 const d=new FormData(form);
 const requirements=[...form.querySelectorAll('[data-weekly-period]')].filter(i=>Number(i.value)>0).map(i=>({class_id:i.dataset.class,subject_id:i.dataset.subject,periods:Number(i.value)}));
 const qualifications=[...form.querySelectorAll('[data-qualification]:checked')].map(i=>({class_id:i.dataset.class,subject_id:i.dataset.subject,teacher_user_id:i.dataset.teacher}));
 return {days:d.getAll('day').map(Number),start:d.get('start'),end:d.get('end'),minutes:Number(d.get('minutes')),break_start:d.get('break_start')||null,break_end:d.get('break_end')||null,requirements,qualifications};
}
export function timetableDraftMarkup(v){
 const slots=list(v.slots).slice().sort((a,b)=>Date.parse(a.begins_at)-Date.parse(b.begins_at)||String(a.class_name).localeCompare(String(b.class_name)));
 const missing=list(v.missing);
 let content='<div class="planner-results"><p class="note">'+esc(slots.length)+' proposed · '+esc(v.already??0)+' already scheduled · '+esc(missing.reduce((n,x)=>n+(Number(x.count)||0),0))+' not placed. Nothing has been published.</p>';
 if(slots.length)content+=table(['Class','Subject','Teacher','Starts','Ends','Room'],slots.map(r=>[r.class_name,r.subject_name,r.teacher_name,clock(r.begins_at,v.time_zone),clock(r.ends_at,v.time_zone),r.room]));
 if(missing.length)content+='<h3>Periods not placed</h3>'+table(['Class','Subject','Remaining','Reason'],missing.map(r=>[r.class_name||'Class removed',r.subject_name||'Subject removed',r.count,r.reason]));
 return content+'</div>';
}
export function mountTimetablePlanner(root,{mode,branches,initial,active,load,rpc,errorText,navigate}){
 let seq=0;
 if(!branches.length){root.innerHTML='<p class="empty">Create a school branch before setting up the timetable.</p>';return ()=>{};}
 root.innerHTML='<section class="card planner-head"><label>Branch<select data-plan-branch>'+branches.map(b=>choice(b.id,b.name)).join('')+'</select></label>'+
  '<button class="quiet" type="button" data-switch-planner>'+ (mode==='settings'?'Create timetable':'Timetable settings')+'</button></section><div data-planner-body></div>';
 const selector=root.querySelector('[data-plan-branch]'),body=root.querySelector('[data-planner-body]');
 selector.value=branches.some(b=>b.id===initial)?initial:branches[0].id;
 root.querySelector('[data-switch-planner]').addEventListener('click',()=>{if(active())navigate(mode==='settings'?'Create timetable':'Timetable settings',selector.value)});
 selector.addEventListener('change',render);
 async function render(){
  const branch=selector.value,step=++seq,current=()=>active()&&seq===step&&selector.value===branch; body.innerHTML='<p role="status">Loading branch timetable…</p>';
  try{
   const data=await load(branch);if(!current())return;
   if(mode==='settings'){
    body.innerHTML=planSettingsMarkup(data);
    const form=body.querySelector('form'),msg=form.querySelector('[data-planner-message]'),submit=form.querySelector('button[type=submit]');
    let version=data.plan.version;
    form.addEventListener('submit',async e=>{
     e.preventDefault();if(!current()||submit.disabled)return;
     const cfg=configFromForm(form);
     if(!cfg.days.length){msg.textContent='Select at least one teaching day.';return;}
     if(Boolean(cfg.break_start)!==Boolean(cfg.break_end)){msg.textContent='Set both break times, or leave both empty.';return;}
     submit.disabled=true;msg.textContent='Saving settings…';
     try{
      const n=await rpc('schools_save_timetable_plan',{p_branch_id:branch,p_version:version,p_config:cfg});
      if(!current())return;
      if(!Number.isInteger(n)||n!==version+1)throw Error('Invalid save');
      version=n;msg.textContent='Timetable settings saved.';
     }catch(err){if(current())msg.textContent=err.code==='40001'?'Settings changed elsewhere. Reload this branch before saving.':errorText(err);}
     finally{if(current())submit.disabled=false;}
    });return;
   }
   if(!data.plan.config?.requirements?.length){
    body.innerHTML='<section class="card"><h2>Set up the branch first</h2><p>Save the teaching days, break and weekly subject periods in Timetable settings.</p><button class="quiet" type="button" data-planner-setup>Open timetable settings</button></section>';
    body.querySelector('[data-planner-setup]').addEventListener('click',()=>{if(current())navigate('Timetable settings',branch)});return;
   }
   const week=schoolMonday(data.plan.time_zone||'UTC');
   body.innerHTML='<section class="card"><h2>Generate a weekly draft</h2><p>The planner leaves existing periods in place. It only proposes the missing periods for the chosen branch.</p>'+
    '<form data-preview-plan><label>Week starting Monday<input type="date" name="week" value="'+esc(week)+'" min="'+esc(week)+'" required></label><button class="action" type="submit">Generate draft</button><p role="status" data-draft-message></p></form></section>'+
    '<section class="card" data-generated-plan hidden></section>';
   const form=body.querySelector('form'),date=form.elements.week,msg=form.querySelector('[data-draft-message]'),submit=form.querySelector('button[type=submit]'),result=body.querySelector('[data-generated-plan]');
   let edit=0;
   date.addEventListener('change',()=>{edit++;result.hidden=true;result.replaceChildren();msg.textContent='';});
   form.addEventListener('submit',async e=>{
    e.preventDefault();if(!current()||submit.disabled)return;
    const day=date.value, revision=++edit, here=()=>current()&&revision===edit&&date.value===day;
    if(new Date(day+'T00:00:00Z').getUTCDay()!==1){msg.textContent='Choose a Monday.';return;}
    submit.disabled=true;msg.textContent='Finding conflict-free periods…';result.hidden=true;
    try{
     const draft=await rpc('schools_preview_auto_timetable',{p_branch_id:branch,p_week:day});
     if(!here())return;
     if(!Array.isArray(draft?.slots)||!Array.isArray(draft?.missing))throw Error('Invalid draft');
     msg.textContent='';result.innerHTML='<h2>Review draft</h2>'+timetableDraftMarkup(draft)+
      (draft.slots.length?'<form data-publish-plan><label><input type="checkbox" name="reviewed" required> I reviewed the proposed periods'+(draft.missing.length?' and want to publish only the ones that fit':'')+'.</label><button class="action" type="submit">Publish timetable</button><p role="status"></p></form>':'');
     result.hidden=false;
     const publish=result.querySelector('[data-publish-plan]');if(!publish)return;
     publish.addEventListener('submit',async event=>{
      event.preventDefault();const save=publish.querySelector('button'),status=publish.querySelector('[role=status]');
      if(!here()||save.disabled||!publish.elements.reviewed.checked)return;
      save.disabled=true;date.disabled=true;selector.disabled=true;submit.disabled=true;status.textContent='Checking for conflicts and publishing…';
      try{
       const n=await rpc('schools_publish_auto_timetable',{p_branch_id:branch,p_week:day,p_reviewed:draft});
       if(!here())return;
       if(n!==draft.slots.length)throw Error('Invalid publish response');
       publish.replaceChildren();result.insertAdjacentHTML('afterbegin','<p class="note" role="status">'+esc(n)+' periods published to the timetable and classes.</p>');
      }catch(error){
       if(!here())return; status.textContent=['40001','23P01'].includes(error.code)?'The timetable changed. Generate a fresh draft before publishing.':errorText(error);save.disabled=false;
      }finally{if(current()){date.disabled=false;selector.disabled=false;submit.disabled=false;}}
     });
    }catch(error){if(here())msg.textContent=errorText(error);}
    finally{if(current())submit.disabled=false;}
   });
  }catch(error){if(current())body.innerHTML='<p role="alert">'+esc(errorText(error))+'</p>';}
 }
 void render();return ()=>{seq++;};
}
