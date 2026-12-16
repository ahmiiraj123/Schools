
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

export function roomSettingsMarkup(rooms){
 return '<section class="card"><h2>Rooms</h2><p class="muted">Only available rooms in this branch are used for new periods. Changing a room’s status does not remove existing periods.</p>'+
  '<form data-add-room class="planner-fields"><label>Room name<input type="text" name="label" required maxlength="80" placeholder="e.g. Room 12"></label><label>Availability<select name="available"><option value="true">Available</option><option value="false">Unavailable</option></select></label><button class="action" type="submit">Add room</button></form>'+
  (list(rooms).length?'<ul class="planner-room-list">'+rooms.map(r=>'<li><strong>'+esc(r.label)+'</strong><span>'+ (r.available?'Available':'Unavailable')+'</span>'+
   '<button class="quiet" type="button" data-room-label="'+esc(r.label)+'" data-room-next="'+(!r.available)+'">'+(r.available?'Mark unavailable':'Mark available')+'</button></li>').join('')+'</ul>':'<p class="muted">No rooms listed for this branch.</p>')+
  '<p role="status" data-room-message></p></section>';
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
  '<section class="card"><h2>Weekly periods per class</h2><p class="muted">Set the number of periods for each subject. Leave a subject at zero to skip it. The planner prefers the class room if it is available.</p>'+
  (classes.length?classes.map(c=>'<details><summary>'+esc(c.name)+' · '+esc(c.room_number||'Room not set')+'</summary>'+
   (c.subjects.length?'<div class="planner-fields">'+c.subjects.map(s=>'<label>'+esc(s.subject_name)+'<input type="number" min="0" max="15" data-weekly-period data-class="'+esc(c.id)+'" data-subject="'+esc(s.subject_id)+'" value="'+esc(requirements.get(key(c.id,s.subject_id))??0)+'"></label>').join('')+'</div>':'<p class="muted">Assign subjects to this class first.</p>')+'</details>').join(''):'<p class="muted">No classes in this branch.</p>')+'</section>'+
  '<section class="card"><h2>Teacher qualifications</h2><p class="muted">Open a teacher, then a class, and tick the subjects they can teach. A class and subject can have only one teacher.</p>'+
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
 const missing=list(v.missing),templateMissing=list(v.template_missing);
 let content='<div class="planner-results"><p class="note">'+esc(slots.length)+' proposed · '+esc(v.already??0)+' already scheduled · '+esc(missing.reduce((n,x)=>n+(Number(x.count)||0),0))+' not placed. Nothing has been published.</p>';
 if(slots.length)content+=table(['Class','Subject','Teacher','Starts','Ends','Room'],slots.map(r=>[r.class_name,r.subject_name,r.teacher_name,clock(r.begins_at,v.time_zone),clock(r.ends_at,v.time_zone),r.room]));
 if(missing.length)content+='<h3>Periods not placed</h3>'+table(['Class','Subject','Remaining','Reason'],missing.map(r=>[r.class_name||'Class removed',r.subject_name||'Subject removed',r.count,r.reason]));
 if(templateMissing.length)content+='<h3>Not in the weekly repeating pattern</h3>'+table(['Class','Subject','Weekly periods','Reason'],templateMissing.map(r=>[r.class_name||'Class removed',r.subject_name||'Subject removed',r.count,r.reason]));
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
    body.innerHTML='<div data-rooms-host></div>'+planSettingsMarkup(data);
    let rooms=list(data.rooms),roomPending=false;
    const host=body.querySelector('[data-rooms-host]');
    const drawRooms=notice=>{host.innerHTML=roomSettingsMarkup(rooms);host.querySelector('[data-room-message]').textContent=notice??''};
    drawRooms();
    async function saveRoom(label,available){
     if(!current()||roomPending)return;
     const message=host.querySelector('[data-room-message]');label=String(label??'').trim();
     if(!label||label.length>80){message.textContent='Enter a room name.';return;}
     roomPending=true;message.textContent='Saving room…';
     try{
      const ok=await rpc('schools_save_timetable_room',{p_branch_id:branch,p_label:label,p_available:available});
      if(!current())return;
      if(ok!==true)throw new Error('Room save not confirmed');
      const updated=await load(branch);
      if(!current())return;
      rooms=list(updated.rooms);drawRooms('Room saved.');
     }catch(error){if(current())message.textContent=errorText(error);}
     finally{roomPending=false;}
    }
    host.addEventListener('submit',event=>{
     const f=event.target.closest('form[data-add-room]');if(!f)return;
     event.preventDefault();const d=new FormData(f);void saveRoom(d.get('label'),d.get('available')==='true');
    });
    host.addEventListener('click',event=>{
     const button=event.target.closest('[data-room-label]');if(button)void saveRoom(button.dataset.roomLabel,button.dataset.roomNext==='true');
    });
    const form=body.querySelector('form[data-save-planner]'),msg=form.querySelector('[data-planner-message]'),submit=form.querySelector('button[type=submit]');
    let version=data.plan.version;
    const boxes=()=>[...form.querySelectorAll('[data-qualification]:checked')];
    form.addEventListener('change',event=>{
     const target=event.target;
     if(!target.hasAttribute('data-qualification')||!target.checked)return;
     if(boxes().some(box=>box!==target&&box.dataset.class===target.dataset.class&&box.dataset.subject===target.dataset.subject)){
      target.checked=false;msg.textContent='This class and subject already has a teacher. Untick the existing teacher first.';
     }
    });
    form.addEventListener('submit',async e=>{
     e.preventDefault();if(!current()||submit.disabled)return;
     const cfg=configFromForm(form);
     if(new Set(cfg.qualifications.map(r=>key(r.class_id,r.subject_id))).size!==cfg.qualifications.length){
      msg.textContent='Assign only one teacher per class and subject. Remove duplicates before saving.';return;
     }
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
   if(!data.plan.config?.requirements?.length&&!data.rolling?.active){
    body.innerHTML='<section class="card"><h2>Set up the branch first</h2><p>Save the teaching days, break and weekly subject periods in Timetable settings.</p><button class="quiet" type="button" data-planner-setup>Open timetable settings</button></section>';
    body.querySelector('[data-planner-setup]').addEventListener('click',()=>{if(current())navigate('Timetable settings',branch)});return;
   }

   const week=schoolMonday(data.plan.time_zone||'UTC');
   const month=(new Intl.DateTimeFormat('en-CA',{timeZone:data.plan.time_zone||'UTC',year:'numeric',month:'2-digit'}).formatToParts().filter(p=>p.type==='year'||p.type==='month').reduce((o,p)=>(o[p.type]=p.value,o),{}));
   const monthValue=month.year+'-'+month.month;
   let rollingState=data.rolling??{};
   const rollingPanel=()=>'<section class="card" data-rolling-panel><h2>Rolling timetable</h2>'+
    (rollingState.active?'<p>Active'+(rollingState.next_month?' · Next month: '+esc(rollingState.next_month.slice(0,7)):'')+'</p>'+
      (rollingState.last_month?'<p class="muted">Last considered: '+esc(rollingState.last_month.slice(0,7))+' · '+esc(rollingState.last_added??0)+' added · '+esc(rollingState.last_skipped??0)+' skipped</p>':'')+
      '<button type="button" class="quiet" data-stop-rolling>Stop rolling timetable</button><p class="muted">Stopping does not remove periods already published.</p>':'<p>Not active for this branch.</p>')+
    (rollingState.last_note?'<p class="muted">'+esc(rollingState.last_note)+'</p>':'')+'<p role="status" data-rolling-message></p></section>';
   body.innerHTML='<section class="card"><h2>Generate timetable</h2><p>Existing periods are kept. Drafts use only available rooms from this branch.</p>'+
    '<form data-preview-plan><label>Schedule type<select name="period"><option value="weekly">Weekly</option><option value="monthly">One month only</option><option value="rolling">Rolling monthly</option></select></label>'+
    '<label data-week-input>Week starting Monday<input type="date" name="week" value="'+esc(week)+'" min="'+esc(week)+'" required></label>'+
    '<label data-month-input hidden>Month<input type="month" name="month" value="'+esc(monthValue)+'" min="'+esc(monthValue)+'" disabled required></label>'+
    '<p class="muted" data-period-help></p><button class="action" type="submit">Generate draft</button><p role="status" data-draft-message></p></form></section>'+
    '<section class="card" data-generated-plan hidden></section><div data-rolling-host>'+rollingPanel()+'</div>';
   const form=body.querySelector('form'),date=form.elements.week,monthInput=form.elements.month,period=form.elements.period,
    msg=form.querySelector('[data-draft-message]'),submit=form.querySelector('button[type=submit]'),result=body.querySelector('[data-generated-plan]');
   const rollingHost=body.querySelector('[data-rolling-host]');
   let edit=0,publishing=false;
   function invalidate(){
    edit++;result.hidden=true;result.replaceChildren();msg.textContent='';
    date.disabled=period.value!=='weekly';monthInput.disabled=period.value==='weekly';
    form.querySelector('[data-week-input]').hidden=date.disabled;form.querySelector('[data-month-input]').hidden=monthInput.disabled;
    form.querySelector('[data-period-help]').textContent=period.value==='rolling'?
     'A fixed weekly pattern from the first full upcoming week repeats each month until stopped. Conflicting periods are skipped, not moved.':
     period.value==='monthly'?'Only dates within the selected calendar month are planned. Nothing repeats automatically.':'Only the selected week is planned.';
   }
   period.addEventListener('change',invalidate);date.addEventListener('change',invalidate);monthInput.addEventListener('change',invalidate);invalidate();
   rollingHost.addEventListener('click',async e=>{
    const b=e.target.closest('[data-stop-rolling]');if(!b||!current()||b.disabled||publishing)return;
    b.disabled=true;const status=rollingHost.querySelector('[data-rolling-message]');status.textContent='Stopping future months…';
    try{rollingState=await rpc('schools_rolling_timetable_control',{p_branch_id:branch,p_stop:true});if(current())rollingHost.innerHTML=rollingPanel();}
    catch(error){if(current()){status.textContent=errorText(error);b.disabled=false}}
   });
   form.addEventListener('submit',async e=>{
    e.preventDefault();if(!current()||submit.disabled||publishing)return;
    const kind=period.value, day=kind==='weekly'?date.value:monthInput.value+'-01', revision=++edit,
      here=()=>current()&&revision===edit&&period.value===kind&&(kind==='weekly'?date.value:monthInput.value+'-01')===day;
    if(kind==='weekly'&&new Date(day+'T00:00:00Z').getUTCDay()!==1){msg.textContent='Choose a Monday.';return;}
    if(kind==='rolling'&&rollingState.active){msg.textContent='Stop the existing rolling timetable before starting another.';return;}
    submit.disabled=true;msg.textContent='Finding conflict-free periods…';result.hidden=true;
    try{
     const draft=await rpc('schools_preview_timetable_period',{p_branch_id:branch,p_mode:kind,p_start:day});
     if(!here())return;
     if(!Array.isArray(draft?.slots)||!Array.isArray(draft?.missing))throw Error('Invalid draft');
     msg.textContent='';result.innerHTML='<h2>Review draft</h2>'+timetableDraftMarkup(draft)+
      (draft.slots.length?'<form data-publish-plan><label><input type="checkbox" name="reviewed" required> '+(kind==='rolling'
       ?'Publish the periods shown and repeat this pattern every month until stopped.':'I reviewed the proposed periods'+(draft.missing.length?' and want to publish only the ones that fit':'')+'.')+
      '</label><button class="action" type="submit">'+(kind==='rolling'?'Publish and start rolling':'Publish timetable')+'</button><p role="status"></p></form>':'');
     result.hidden=false;
     const publish=result.querySelector('[data-publish-plan]');if(!publish)return;
     publish.addEventListener('submit',async event=>{
      event.preventDefault();const save=publish.querySelector('button'),status=publish.querySelector('[role=status]');
      if(!here()||save.disabled||publishing||!publish.elements.reviewed.checked)return;
      publishing=true;save.disabled=true;date.disabled=true;monthInput.disabled=true;period.disabled=true;selector.disabled=true;submit.disabled=true;
      status.textContent='Checking again and publishing…';
      try{
       const n=await rpc('schools_publish_timetable_period',{p_branch_id:branch,p_mode:kind,p_start:day,p_reviewed:draft});
       if(!here())return;
       if(n!==draft.slots.length)throw Error('Invalid publish response');
       publish.replaceChildren();result.insertAdjacentHTML('afterbegin','<p class="note" role="status">'+esc(n)+' periods published.'+(kind==='rolling'?' Rolling monthly is active.':'')+'</p>');
       if(kind==='rolling'){
        try{rollingState=await rpc('schools_rolling_timetable_control',{p_branch_id:branch});}catch{rollingState={active:true};}
        if(here())rollingHost.innerHTML=rollingPanel();
       }
      }catch(error){
       if(!here())return;status.textContent=['40001','23P01'].includes(error.code)?'The timetable changed. Generate a fresh draft before publishing.':errorText(error);save.disabled=false;
      }finally{publishing=false;if(current()){date.disabled=kind!=='weekly';monthInput.disabled=kind==='weekly';period.disabled=false;selector.disabled=false;submit.disabled=false;}}
     });
    }catch(error){if(here())msg.textContent=errorText(error);}
    finally{if(current())submit.disabled=false;}
   });
  }catch(error){if(current())body.innerHTML='<p role="alert">'+esc(errorText(error))+'</p>';}
 }
 void render();return ()=>{seq++;};
}
