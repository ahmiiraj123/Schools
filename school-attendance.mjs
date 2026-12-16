const marks=['present','late','absent','excused'];
const uuid=value=>/^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$/i.test(String(value));
const name=value=>String(value??'');
const label=value=>value?name(value).replace(/^./,x=>x.toUpperCase()):'Unmarked';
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
function lessonLabel(row){return time(row.begins_at)+'–'+time(row.ends_at)+' UTC';}
const units=[['total','Total students'],['present','Present'],['absent','Absent'],['late','Late'],['unmarked','Unmarked'],['excused','Excused']];
const markKey=value=>marks.includes(value)?value:'unmarked';
const order=(a,b)=>name(a.name).localeCompare(name(b.name),undefined,{numeric:true,sensitivity:'base'});

export async function mountSchoolsAttendance(root,{school,roles,rpc,records,live=()=>true,branchId=null,initialClass=null}){
 const doc=root.ownerDocument;
 const el=(tag,txt,cls)=>{const n=doc.createElement(tag);if(txt!==undefined)n.textContent=txt;if(cls)n.className=cls;return n;};
 const caps=attendanceMode(roles);
 const pageSize=50;
 let day=new Date().toISOString().slice(0,10),mode=caps.lesson&&!caps.daily?'lesson':'daily',
  classId=uuid(initialClass)?initialClass:'',subjectId='',lessonId='',statusFilter='',offset=0,lessons=[],lessonDate='',generation=0;
 const settings=el('div',undefined,'row attendance-settings'), output=el('div',undefined,'stack');
 const p=el('p',undefined,'muted');root.replaceChildren(settings,p,output);
 const active=serial=>live()&&serial===generation;
 const scope=()=>({p_school_id:school});
 const option=(value,text)=>{const o=el('option',text);o.value=value;return o;};
 function field(labelText,key,control){
  const id='attendance-'+key;control.id=id;const l=el('label',labelText);l.htmlFor=id;const w=el('div');w.append(l,control);return w;
 }
 function picker(key,title,values,value,empty,onChange){
  const n=el('select');n.append(option('',empty),...values.map(r=>option(r.id,r.name)));n.value=value;n.addEventListener('change',()=>onChange(n.value));return field(title,key,n);
 }
 function button(txt,onClick,cls='quiet'){
  const b=el('button',txt,cls);b.type='button';b.addEventListener('click',onClick);return b;
 }
 function message(txt,cls='muted'){const n=el('p',txt,cls);n.setAttribute('role',cls==='note warn'?'alert':'status');return n;}
 function clearSelection(){classId='';subjectId='';lessonId='';statusFilter='';offset=0;}
 function resetFilter(){statusFilter='';offset=0;}
 function goList(){clearSelection();void load();}
 function goSubjects(){subjectId='';lessonId='';resetFilter();void load();}
 function renderSettings(){
  const date=el('input');date.type='date';date.value=day;
  date.addEventListener('change',()=>{if(!date.value)return;day=date.value;clearSelection();void load();});
  settings.replaceChildren(field('Register date (UTC)','date',date));
  if(caps.daily&&caps.lesson){
   const choice=el('select');choice.append(option('daily','Daily attendance'),option('lesson','Lesson attendance'));choice.value=mode;
   choice.addEventListener('change',()=>{mode=choice.value;clearSelection();renderSettings();void load();});
   settings.prepend(field('Register type','type',choice));
  }
  settings.append(button('Refresh attendance',()=>{lessonDate='';void load();}));
  p.textContent=mode==='lesson'?'Open a class and subject to view or mark each scheduled period. Lesson marks do not change daily attendance.':'Daily attendance uses one mark per student for the selected date.';
 }
 function summary(title,stats){
  const area=el('section',undefined,'card attendance-summary'), grid=el('div',undefined,'attendance-summary-grid');
  if(!stats||!Number.isInteger(stats.total))return area;
  area.append(el('h2',title),grid);
  for(const [key,title] of units){
   const item=el('div',undefined,'attendance-metric attendance-'+key);
   item.append(el('strong',Number.isInteger(stats[key])?String(stats[key]):'0'),el('span',title));grid.append(item);
  }
  return area;
 }
 function classCards(classes){
  const panel=el('section',undefined,'card');panel.append(el('h2','Classes'));
  if(!classes.length){panel.append(message('No classes in this attendance view.'));return panel;}
  const grid=el('div',undefined,'attendance-class-grid');
  for(const row of [...classes].sort(order)){
   if(!uuid(row.id))continue;
   const card=button(row.name||'Class',()=>{classId=row.id;subjectId='';lessonId='';resetFilter();void load();},'attendance-class-card');
   if(row.branch_name)card.append(el('small',row.branch_name));
   if(row.summary)card.append(el('small',String(row.summary.total)+' students · '+String(row.summary.unmarked)+' unmarked'));
   if(Number.isInteger(row.lessons))card.append(el('small',row.lessons+' scheduled lesson'+(row.lessons===1?'':'s')));
   grid.append(card);
  }
  panel.append(grid);return panel;
 }
 function lessonClasses(){
  const map=new Map();
  for(const row of lessons){
   if(!map.has(row.class_id))map.set(row.class_id,{id:row.class_id,name:row.class_name,lessons:0});
   map.get(row.class_id).lessons++;
  }
  return [...map.values()];
 }
 function subjectCards(c){
  const subjects=new Map();
  for(const lesson of matchingLessons(lessons,c.id)){
   if(!subjects.has(lesson.subject_id))subjects.set(lesson.subject_id,{id:lesson.subject_id,name:lesson.subject_name,count:0});
   subjects.get(lesson.subject_id).count++;
  }
  const panel=el('section',undefined,'card attendance-subjects'),grid=el('div',undefined,'attendance-class-grid');
  panel.append(el('h2',name(c.name)+' · Subjects'),grid);
  for(const subject of [...subjects.values()].sort(order)){
   const card=button(subject.name||'Subject',()=>{subjectId=subject.id;lessonId='';resetFilter();void load();},'attendance-class-card');
   card.append(el('small',subject.count+' period'+(subject.count===1?'':'s')+' on this date'));grid.append(card);
  }
  return panel;
 }
 function renderStudents({rows,has_more,title,editable,serial,kind='daily',lesson=null,allowFilter=true}){
  const panel=el('section',undefined,'card attendance-students'), head=el('div',undefined,'row between'), grid=el('div',undefined,'attendance-student-grid');
  const report=message('');
  head.append(el('h2',title));
  if(allowFilter){
   const criteria=units.filter(([key])=>key!=='total').map(([id,name])=>({id,name}));
   head.append(picker('status','Attendance status',criteria,statusFilter,'All statuses',value=>{statusFilter=value;offset=0;void load();}));
  }
  panel.append(head,report,grid);
  for(const row of rows){
   if(!uuid(row.student_id))continue;
   const state=markKey(row.status);
   const profile=el('article',undefined,'attendance-student attendance-'+state);
   const title=el('div',undefined,'attendance-student-title');
   title.append(el('strong',name(row.display_name)),el('small',name(row.student_number)),el('span',label(state),'attendance-chip'));profile.append(title);
   if(editable){
    const form=el('form',undefined,'attendance-mark-form'), pick=el('select'), save=el('button','Save','quiet'), feedback=message('');
    pick.append(option('','Select status'),...marks.map(value=>option(value,label(value))));pick.value=state==='unmarked'?'':state;
    save.type='submit';form.append(field('Status for '+name(row.display_name),'mark-'+row.student_id,pick),save,feedback);
    form.addEventListener('submit',async e=>{
     e.preventDefault();if(!active(serial)||save.disabled||!marks.includes(pick.value))return;
     const next=pick.value;save.disabled=true;feedback.textContent='Saving…';
     try{
      if(kind==='lesson'){
       const args=lessonMark(school,lesson,row.student_id,next);if(!args)return;
       await rpc('schools_mark_lesson_attendance',args);
      }else await rpc('schools_set_attendance',{...scope(),p_student_id:row.student_id,p_day:day,p_status:next});
      if(active(serial))await load('Attendance saved.');
     }catch{if(active(serial))feedback.textContent='Not saved. Check your access and try again.';}
     finally{if(active(serial))save.disabled=false;}
    });
    profile.append(form);
   }
   grid.append(profile);
  }
  if(!rows.length)panel.append(message('No students match this view.'));
  const pages=el('div',undefined,'row');
  if(offset>0)pages.append(button('Previous students',()=>{offset=Math.max(0,offset-pageSize);void load();}));
  if(has_more)pages.append(button('Next students',()=>{offset+=pageSize;void load();}));
  panel.append(pages);return panel;
 }
 async function load(confirmation=''){
  const serial=++generation;output.replaceChildren(message('Loading attendance…'));
  const chosenClass=classId, chosenLesson=lessonId, chosenDate=day, chosenSubject=subjectId;
  try{
   let panels=[];
   if(mode==='daily'&&caps.markDaily){
    const data=await rpc('schools_attendance_daily_workspace',{...scope(),p_day:chosenDate,p_branch_id:branchId,p_class_id:chosenClass||null,p_status:statusFilter||null,p_limit:pageSize,p_offset:offset});
    if(!active(serial))return;
    if(!Array.isArray(data?.classes)||!Array.isArray(data?.roster))throw Error();
    const c=data.classes.find(r=>r.id===chosenClass);
    if(chosenClass&&!c){goList();return;}
    if(c){
     panels=[button('Back to classes',goList),button('Subject attendance',()=>{mode='lesson';goSubjects();renderSettings();}),summary(name(c.name)+' attendance summary',c.summary),
      renderStudents({rows:data.roster,has_more:data.has_more,title:'Students in '+name(c.name),editable:true,serial})];
    }else{
     panels=[summary('Overall daily attendance',data.summary),classCards(data.classes)];
    }
   }else if(mode==='lesson'){
    if(lessonDate!==chosenDate){
     const data=await rpc('schools_attendance_lessons',{...scope(),p_day:chosenDate,p_class_id:null,p_subject_id:null,...(branchId?{p_branch_id:branchId}:{})});
     if(!active(serial))return;
     if(!Array.isArray(data))throw Error();
     lessons=data.filter(r=>uuid(r.id)&&uuid(r.class_id)&&uuid(r.subject_id));lessonDate=chosenDate;
    }
    const c=lessonClasses().find(r=>r.id===chosenClass);
    if(chosenClass&&!c){goList();return;}
    if(!c){
     panels=lessons.length?[classCards(lessonClasses())]:[message(caps.markDaily?
      'No scheduled lessons for this date and branch. Choose another date or check the timetable.':
      'No lessons are assigned to you on this date in this branch. Choose another date or ask your school administrator to check your timetable and teaching assignments.')];
    }else if(!chosenSubject){
     panels=[button('Back to classes',goList),subjectCards(c)];
    }else{
     const eligible=matchingLessons(lessons,chosenClass,chosenSubject).sort((a,b)=>Date.parse(a.begins_at)-Date.parse(b.begins_at)||a.id.localeCompare(b.id));
     const lesson=eligible.find(r=>r.id===chosenLesson)??eligible[0];
     if(!lesson){goSubjects();return;}
     const options=el('section',undefined,'card attendance-lesson-options');
     options.append(el('h2',name(c.name)+' · '+name(lesson.subject_name)));
     if(eligible.length>1){
      const periods=el('div',undefined,'attendance-period-list');periods.setAttribute('aria-label','Scheduled periods');
      for(const item of eligible){
       const period=button(lessonLabel(item),()=>{lessonId=item.id;resetFilter();void load();});
       period.setAttribute('aria-pressed',String(item.id===lesson.id));periods.append(period);
      }
      options.append(periods);
     }else options.append(message(lessonLabel(lesson)));
     const outcome=await rpc('schools_attendance_lesson_workspace',{...scope(),p_lesson_id:lesson.id,p_status:statusFilter||null,p_limit:pageSize,p_offset:offset});
     if(!active(serial))return;
     if(!Array.isArray(outcome?.roster))throw Error();
     panels=[button('Back to subjects',goSubjects),options,summary(name(lesson.subject_name)+' attendance summary',outcome.summary),
      renderStudents({rows:outcome.roster,has_more:outcome.has_more,title:'Students · '+name(lesson.subject_name),editable:true,serial,kind:'lesson',lesson:lesson.id})];
    }
   }else{
    // Existing row security determines which children a parent or pupil can see.
    const people=await records('school_students','id,display_name,student_number',{limit:51,offset,order:'student_number.asc,id.asc'});
    if(!active(serial))return;
    if(!Array.isArray(people))throw Error();
    let rows=people.slice(0,50).filter(r=>uuid(r.id)).map(r=>({...r,student_id:r.id,status:'unmarked'}));
    if(rows.length){
     const daily=await records('school_attendance','student_id,status',{limit:50,filters:{day:'eq.'+chosenDate,student_id:'in.('+rows.map(r=>r.id).join(',')+')'}});
     if(!active(serial))return;
     if(!Array.isArray(daily))throw Error();
     const map=new Map(daily.map(x=>[x.student_id,x.status]));
     rows=rows.map(r=>({...r,status:map.get(r.id)||'unmarked'}));
    }
    panels=[renderStudents({rows,has_more:people.length>50,title:'Daily attendance',editable:false,serial,allowFilter:false})];
   }
   if(active(serial))output.replaceChildren(...(confirmation?[message(confirmation)]:[]),...panels);
  }catch(e){if(active(serial))output.replaceChildren(message(e?.code==='PGRST202'?'Attendance is not available on the connected backend.':'Could not load attendance. Refresh and try again.','note warn'));}
 }
 renderSettings();await load();
}
