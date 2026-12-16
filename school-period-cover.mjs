export async function mountPeriodCover(root,{current,call,errorText}){
 const el=(tag,text)=>{const n=root.ownerDocument.createElement(tag);if(text)n.textContent=text;return n;};
 const heading=el('h2','Substitute cover'),help=el('p','Choose a period today, or an upcoming period whose teacher has approved leave.');
 const list=el('div'), status=el('p','Loading available periods…');status.setAttribute('role','status');
 root.replaceChildren(heading,help,status,list);
 let data;
 try{data=await call('schools_period_cover_options',{});}catch(e){if(current())status.textContent=errorText(e);return;}
 if(!current())return;
 const display=()=>{try{return new Intl.DateTimeFormat(undefined,{timeZone:data.time_zone,dateStyle:'medium',timeStyle:'short'});}catch{return new Intl.DateTimeFormat();}};
 const fmt=display(), choices=(data.teachers??[]).filter(t=>t.membership_active===true);
 const section=(title,periods)=>{
  const details=el('details'),summary=el('summary',title+' ('+periods.length+')');
  details.append(summary);if(!periods.length){details.append(el('p','No eligible periods.'));return details;}
  for(const r of periods){
   const item=el('div'),line=el('p',r.branch_name+' · '+r.class_name+' · '+r.subject_name+' · '+fmt.format(new Date(r.begins_at))+' · '+r.room+' · '+r.teacher_name);
   item.append(line);
   if(r.locked){item.append(el('p','Attendance already started: teacher change locked.'));details.append(item);continue;}
   const label=el('label','Substitute teacher'),pick=el('select'),button=el('button',r.covering?'Change substitute':'Assign substitute'),feedback=el('p');
   pick.required=true;feedback.setAttribute('role','status');button.type='submit';
   const blank=el('option','Choose an active teacher');blank.value='';pick.append(blank);
   for(const t of choices.filter(t=>t.user_id!==r.teacher_user_id)){
    const o=el('option',t.display_name||t.email||'Teacher');o.value=t.user_id;pick.append(o);
   }
   const f=el('form');f.className='row';label.append(pick);f.append(label,button,feedback);item.append(f);
   f.addEventListener('submit',async e=>{
    e.preventDefault();if(!current()||button.disabled||!choices.some(t=>t.user_id===pick.value&&t.user_id!==r.teacher_user_id))return;
    button.disabled=true;pick.disabled=true;feedback.textContent='Assigning for this period…';
    try{
     const id=await call('schools_save_period_teacher',{p_lesson_id:r.id,p_teacher:pick.value,p_expected_teacher:r.teacher_user_id});
     if(!current())return;if(id!==r.id)throw Error('Assignment unconfirmed');
     const t=choices.find(x=>x.user_id===pick.value);feedback.textContent='Substitute assigned for this period only.';
     line.textContent=line.textContent.slice(0,-r.teacher_name.length)+(t.display_name||t.email||'Substitute teacher');
     r.teacher_user_id=pick.value;r.teacher_name=t.display_name||t.email||'Substitute teacher';
    }catch(error){if(current()){feedback.textContent=errorText(error);button.disabled=false;pick.disabled=false;}}
   });
   details.append(item);
  }
  return details;
 };
 status.textContent='Times shown in the school time zone. Changes affect only the selected period.';
 list.append(section('Today',(data.periods??[]).filter(r=>!r.future_leave)),section('Upcoming on approved leave',(data.periods??[]).filter(r=>r.future_leave)));
}

export async function mountMyPeriodCover(root,{current,call}){
 try{
  const data=await call();if(!current()||!data?.periods?.length)return;
  const doc=root.ownerDocument,fmt=new Intl.DateTimeFormat(undefined,{timeZone:data.time_zone,dateStyle:'medium',timeStyle:'short'});
  const h=doc.createElement('h2');h.textContent='Cover and make-up lessons';root.hidden=false;root.replaceChildren(h);
  const list=doc.createElement('ul');root.append(list);
  for(const p of data.periods){
   const item=doc.createElement('li');item.textContent=fmt.format(new Date(p.begins_at))+' · '+p.branch_name+' · '+p.class_name+' · '+p.subject_name+' · '+p.room;list.append(item);
  }
 }catch{ /* Preserve the regular timetable if supplementary cover is unavailable. */ }
}
