const marks=['present','late','absent','excused'];
const uuid=value=>/^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$/i.test(String(value));
const name=value=>String(value??'');
const label=value=>value?name(value).replace(/^./,x=>x.toUpperCase()):'Not recorded';
export function attendanceMode(roles){
 const admin=roles.some(r=>['owner','administrator','principal','vice_principal'].includes(r));
 return {daily:admin||!roles.includes('teacher'), markDaily:admin, lesson:admin||roles.includes('teacher')};
}
export function matchingLessons(rows,classId='',subjectId=''){
 return rows.filter(r=>(!classId||r.class_id===classId)&&(!subjectId||r.subject_id===subjectId));
}
export function lessonMark(scope,lessonId,studentId,mark){
 if(!uuid(lessonId)||!uuid(studentId)||!marks.includes(mark))return null;
 return {p_school_id:scope,p_lesson_id:lessonId,p_student_id:studentId,p_status:mark};
}
const fmt=new Intl.DateTimeFormat('en-GB',{timeZone:'UTC',hour:'2-digit',minute:'2-digit',hourCycle:'h23'});
function time(date){const d=new Date(date);return Number.isFinite(d.getTime())?fmt.format(d):'—'}
function lessonLabel(row){return [time(row.begins_at)+'–'+time(row.ends_at)+' UTC',row.class_name,row.subject_name].filter(Boolean).join(' · ');}
export async function mountSchoolsAttendance(root,{school,roles,rpc,records,live=()=>true,branchId=null}){
 const doc=root.ownerDocument;
 const el=(tag,txt,cls)=>{const n=doc.createElement(tag);if(txt!==undefined)n.textContent=txt;if(cls)n.className=cls;return n;};
 const caps=attendanceMode(roles);
 let day=new Date().toISOString().slice(0,10), mode=caps.lesson&&!caps.daily?'lesson':'daily', classId='',subjectId='',lessonId='',offset=0,lessons=[],generation=0;
 const heading=el('div',undefined,'row'), settings=el('div',undefined,'row'), filter=el('div',undefined,'row'), output=el('div',undefined,'stack');
 const p=el('p',undefined,'muted');root.replaceChildren(heading,p,settings,filter,output);
 function option(value,text){const o=el('option',text);o.value=value;return o}
 function field(labelText,key,control){const id='attendance-'+key;control.id=id;const l=el('label',labelText);l.htmlFor=id;const w=el('div');w.append(l,control);return w;}
 function picker(which,title,rows,value,empty,onChange){
  const n=el('select');n.append(option('',empty),...rows.map(r=>option(r.id,r.name)));n.value=value;n.addEventListener('change',()=>onChange(n.value));return field(title,which,n);
 }
 function button(txt,onClick){const b=el('button',txt,'quiet');b.type='button';b.addEventListener('click',onClick);return b}
 const current=token=>live()&&token===generation;
 function error(error){return error?.code==='PGRST202'||error?.status===404?'Lesson attendance is not available on the connected backend.':'Could not load this register. Refresh and try again.'}
 function scope(){return {p_school_id:school}}
 function renderSettings(){
  const date=el('input');date.type='date';date.value=day;date.addEventListener('change',()=>{if(!date.value)return;day=date.value;clearFilters();void load()});
  settings.replaceChildren(field('Register date (UTC)','date',date));
  if(caps.daily&&caps.lesson){
    const choice=el('select');choice.append(option('daily','Daily attendance'),option('lesson','Lesson attendance'));choice.value=mode;
    choice.addEventListener('change',()=>{mode=choice.value;clearFilters();renderSettings();void load()});
    settings.prepend(field('Register type','type',choice));
  }
  p.textContent=mode==='lesson'?'Mark the selected timetable lesson. This does not change daily attendance.':'Daily attendance is one record per student per day. It does not change individual lesson registers.';
  heading.replaceChildren(el('h2',mode==='lesson'?'Lesson attendance':'Daily attendance'),button('Refresh register',()=>void load()));
 }
 function clearFilters(){classId='';subjectId='';lessonId='';offset=0;lessons=[];filter.replaceChildren();}
 const allowedIds=(rows,key,labelKey)=>[...new Map(rows.filter(r=>uuid(r[key])).map(r=>[r[key],{id:r[key],name:name(r[labelKey])}])).values()];
 function renderFilters(){
  if(mode!=='lesson'){filter.replaceChildren();return;}
  const subjects=allowedIds(matchingLessons(lessons,classId),'subject_id','subject_name');
  if(subjectId&&!subjects.some(s=>s.id===subjectId))subjectId='';
  const eligible=matchingLessons(lessons,classId,subjectId);
  if(!eligible.some(r=>r.id===lessonId))lessonId='';
  filter.replaceChildren(
   picker('class','Class',allowedIds(lessons,'class_id','class_name'),classId,'All assigned classes',v=>{classId=v;subjectId='';lessonId='';offset=0;renderFilters();void loadRoster()}),
   picker('subject','Subject',subjects,subjectId,'All subjects',v=>{subjectId=v;lessonId='';offset=0;renderFilters();void loadRoster()}),
   picker('lesson','Lesson',eligible.map(r=>({id:r.id,name:lessonLabel(r)})),lessonId,'Select a scheduled lesson',v=>{lessonId=v;offset=0;void loadRoster()})
  );
 }
 async function load(){
  const token=++generation;output.replaceChildren(el('p','Loading attendance…','muted'));
  try{
   if(mode==='lesson'){
    const list=await rpc('schools_attendance_lessons',{...scope(),p_day:day,p_class_id:null,p_subject_id:null,...(branchId?{p_branch_id:branchId}:{})});
    if(!current(token))return;
    if(!Array.isArray(list))throw Error('Unexpected lesson response');
    lessons=list.filter(r=>uuid(r.id)&&uuid(r.class_id)&&uuid(r.subject_id));renderFilters();
   }
   if(current(token))await loadRoster();
  }catch(e){if(current(token)){clearFilters();const note=el('p',error(e),'note warn');note.setAttribute('role','alert');output.replaceChildren(note)}}
 }
 async function loadRoster(){
  const token=++generation, selected=lessonId, page=offset, stamp=day, register=mode;
  output.replaceChildren(el('p','Loading register…','muted'));
  try{
   let rows, more;
   if(register==='lesson'){
    const lesson=matchingLessons(lessons,classId,subjectId).find(r=>r.id===selected);
    if(!lesson){output.replaceChildren(el('p',lessons.length?'Select a scheduled lesson to view its roster.':'No accessible lessons on this date.','muted'));return;}
    rows=await rpc('schools_lesson_attendance',{...scope(),p_lesson_id:selected,p_limit:50,p_offset:page});
    if(!Array.isArray(rows))throw Error('Unexpected roster response');
    more=rows.length===50;
    if(current(token))renderRows(rows,more,lessonLabel(lesson),true);
   }else{
    const people=await records('school_students','id,display_name,student_number',{limit:51,offset:page,order:'student_number.asc,id.asc'});
    if(!current(token))return;
    if(!Array.isArray(people))throw Error('Unexpected student response');
    rows=people.slice(0,50).filter(r=>uuid(r.id));more=people.length>50;
    if(rows.length){
     const daily=await records('school_attendance','student_id,status',{limit:50,filters:{day:'eq.'+stamp,student_id:'in.('+rows.map(r=>r.id).join(',')+')'}});
     if(!current(token))return;
     const status=new Map(daily.map(x=>[x.student_id,x.status]));
     rows=rows.map(r=>({...r,student_id:r.id,status:status.get(r.id)}));
    }
    if(current(token))renderRows(rows,more,'Daily register · '+stamp,caps.markDaily);
   }
  }catch(e){if(current(token)){const note=el('p',error(e),'note warn');note.setAttribute('role','alert');output.replaceChildren(note)}}
  function renderRows(rows,more,title,editable){
   const h=el('h3',title), list=el('div',undefined,'stack'), pager=el('div',undefined,'row');
   for(const row of rows){
    if(!uuid(row.student_id))continue;
    const item=el('div',undefined,'card'), detail=el('p',label(row.status),'muted');
    item.append(el('strong',name(row.display_name)),el('p',name(row.student_number),'muted'),detail);
    if(editable){
     const form=el('form',undefined,'row'), pick=el('select'), save=el('button','Save attendance','quiet'), feedback=el('span');
     const id='attendance-mark-'+row.student_id;pick.id=id;pick.append(option('','Select status'),...marks.map(m=>option(m,label(m))));pick.value=marks.includes(row.status)?row.status:'';
     save.type='submit';feedback.setAttribute('role','status');
     form.append(field('Status for '+name(row.display_name),'mark-'+row.student_id,pick),save,feedback);
     form.addEventListener('submit',async event=>{
      event.preventDefault();
      if(!current(token)||save.disabled||!marks.includes(pick.value))return;
      const next=pick.value;
      save.disabled=true;feedback.textContent='Saving…';
      try{
       if(register==='lesson'){
        const args=lessonMark(school,selected,row.student_id,next);if(!args)return;
        await rpc('schools_mark_lesson_attendance',args);
       }else await rpc('schools_set_attendance',{...scope(),p_student_id:row.student_id,p_day:stamp,p_status:next});
       if(current(token)){detail.textContent=label(next);feedback.textContent='Saved.';}
      }catch{if(current(token))feedback.textContent='Not saved. Check access and try again.';}
      finally{if(current(token))save.disabled=false;}
     });
     item.append(form);
    }
    list.append(item);
   }
   if(!rows.length)list.append(el('p','No accessible students on this page.','muted'));
   if(page>0)pager.append(button('Previous page',()=>{offset=Math.max(0,offset-50);void loadRoster()}));
   if(more)pager.append(button('Next page',()=>{offset+=50;void loadRoster()}));
   output.replaceChildren(h,list,pager);
  }
 }
 renderSettings();await load();
}
