const make=(root,tag,label)=>{const e=document.createElement(tag);if(label!=null)e.textContent=label;root.append(e);return e};
const button=(root,label,action,style='quiet')=>{const e=make(root,'button',label);e.type='button';e.className=style;e.addEventListener('click',action);return e};
const opt=(root,id,label)=>{const e=make(root,'option',label);e.value=id;return e};
const status=(root,label)=>{const e=make(root,'p',label);e.setAttribute('role','status');return e};
const byName=(a,b)=>a.name.localeCompare(b.name,undefined,{numeric:true,sensitivity:'base'});
export function filterTeachers(rows,query){
 const q=query.trim().toLocaleLowerCase();
 return rows.filter(t=>t.name.toLocaleLowerCase().includes(q)).sort((a,b)=>Number(b.active)-Number(a.active)||byName(a,b));
}

export async function mountSchoolTeachers(root,{call,active,errorText,branchName}){
 let teacherSeq=0,classSeq=0,busy=false;
 const directory=make(root,'section');directory.className='card';
 make(directory,'h2','Teacher directory');
 make(directory,'p',branchName?'Teachers are shared across the school. Class choices are limited to '+branchName+'.':'Choose a teacher to link classes and subjects across your school.');
 const search=make(make(directory,'label','Find a teacher'),'input');search.type='search';search.placeholder='Search by name';
 const table=make(directory,'div');table.className='row teachers-directory-list';
 const main=make(root,'section');main.className='card';main.hidden=true;
 const report=status(directory,'Loading teachers…');
 let teachers=[],selected=null;
 function directoryRows(){
  table.replaceChildren();
  const visible=filterTeachers(teachers,search.value||'');
  report.textContent=visible.length?visible.length+' teacher'+(visible.length===1?'':'s'):'No teachers found.';
  for(const t of visible){
   const control=button(table,t.name+(t.active?'':' · Inactive'),()=>{if(!busy)void openTeacher(t)});
   control.setAttribute('aria-pressed',String(selected?.id===t.id)); control.disabled=busy;
  }
 }
 search.addEventListener('input',directoryRows);
 try{
  const list=await call({});if(!active())return;teachers=list.teachers;if(!Array.isArray(teachers))throw Error();directoryRows();
 }catch(e){if(active())report.textContent=errorText(e);return;}
 async function openTeacher(teacher){
  if(!active())return;
  const run=++teacherSeq;classSeq++;selected=teacher;directoryRows();
  const current=()=>active()&&run===teacherSeq;
  main.hidden=false;main.replaceChildren();
  make(main,'h2',teacher.name);
  const hint=status(main,'Loading classes…');
  try{
   const data=await call({p_teacher_id:teacher.id});if(!current())return;
   const classes=data.classes;if(!Array.isArray(classes))throw Error();
   hint.textContent=data.active?'Choose a class to review or update its subjects. Each class subject has one teacher.':'Inactive teachers cannot receive new assignments. Existing links can still be viewed.';
   if(!classes.length){make(main,'p','No classes are available in this view.');return;}
   const picker=make(make(main,'label','Class'),'select');opt(picker,'','Choose a class');
   const all=[...classes].sort((a,b)=>Number(b.linked)-Number(a.linked)||a.branch.localeCompare(b.branch)||byName(a,b));
   const display=c=>c.name+' · '+c.branch+' · '+c.year;
   for(const c of all)opt(picker,c.id,display(c)+(c.linked?' (linked)':''));
   const links=make(main,'p');links.className='muted';
   const updateLinks=()=>{const linked=all.filter(c=>c.linked);links.textContent=linked.length?'Linked classes: '+linked.map(display).join('; '):'No classes linked in this view.';};
   updateLinks();
   const detail=make(main,'div');
   picker.addEventListener('change',()=>void openClass());
   async function openClass(){
    const seq=++classSeq,c=all.find(r=>r.id===picker.value);detail.replaceChildren();if(!c)return;
    const live=()=>current()&&seq===classSeq&&picker.value===c.id;
    const message=status(detail,'Loading class subjects…');
    try{
     let snapshot=await call({p_teacher_id:teacher.id,p_class_id:c.id});if(!live())return;
     if(!Array.isArray(snapshot.subjects)||!Array.isArray(snapshot.selected)||typeof snapshot.linked!=='boolean')throw Error();
     message.textContent=snapshot.linked?'This teacher is linked to the class.':'Saving will link this teacher to the class.';
     const form=make(detail,'form');form.className='teachers-subject-form';
     const fields=make(form,'fieldset');make(fields,'legend','Class subjects');
     const allowed=snapshot.subjects.map(s=>{
      const label=make(fields,'label');const input=make(label,'input');input.type='checkbox';input.checked=snapshot.selected.includes(s.id);input.disabled=!data.active;
      make(label,'span',s.name);return [s.id,input];
     });
     if(!allowed.length){const empty=make(fields,'p','No subjects have been assigned to this class. You can still link the teacher to the class.');empty.className='muted';}
     if(!data.active)return;
     const save=make(form,'button',snapshot.linked?'Save subjects':'Link class');save.type='submit';save.className='action';
     form.addEventListener('submit',async e=>{
      e.preventDefault();if(!live()||busy||save.disabled)return;
      const selected=allowed.filter(([,box])=>box.checked).map(([id])=>id);
      busy=true;directoryRows();save.disabled=true;picker.disabled=true;fields.disabled=true;message.textContent='Saving class and subjects…';
      let stale=false;
      try{
       const saved=await call({p_teacher_id:teacher.id,p_class_id:c.id,p_subject_ids:selected,p_expected_subjects:snapshot.selected,p_expected_linked:snapshot.linked});
       if(!live())return;
       if(saved.linked!==true||!Array.isArray(saved.selected)||saved.selected.length!==selected.length||saved.selected.some(id=>!selected.includes(id)))throw Error();
       snapshot={...snapshot,...saved};c.linked=true;updateLinks();
       for(const o of picker.options)if(o.value===c.id)o.textContent=display(c)+' (linked)';
       save.textContent='Save subjects';message.textContent='Class and subjects saved.';
      }catch(e){if(live()){stale=e.code==='40001';message.textContent=stale?'These links changed. Reopen the class before saving.':errorText(e);
       if(stale)button(detail,'Reload class links',()=>void openClass());}}
      finally{busy=false;if(current())directoryRows();if(live()){save.disabled=stale;picker.disabled=false;fields.disabled=stale;}}
     });
    }catch(e){if(live())message.textContent=errorText(e);}
   }
  }catch(e){if(current())hint.textContent=errorText(e);}
 }
}
