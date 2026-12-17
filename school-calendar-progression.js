import {monthDays,dayEvents,monthWindow} from "./school-calendar-month.mjs?v=1";
(() => {
"use strict";
const allowed=["owner","principal","vice_principal","administrator"];
const eventCols="id,title,starts_at,ends_at,published", progressionCols="id,student_id,from_class_id,to_class_id,decision,effective_day";
function add(root,tag,text){const n=root.ownerDocument.createElement(tag);if(text!==undefined)n.textContent=text;root.append(n);return n;}
function field(root,label,type){const wrapper=add(root,"p");const l=add(wrapper,"label",label+" ");const i=add(l,type==="select"?"select":"input");if(type!=="select")i.type=type;i.required=type!=="checkbox";return i;}
function option(i,value,label){const o=add(i,"option",label);o.value=value;}
const formatDate=x=>new Intl.DateTimeFormat(undefined,{dateStyle:"medium",timeStyle:"short"}).format(new Date(x));
function local(x){const t=new Date(x);return new Date(t.getTime()-60000*t.getTimezoneOffset()).toISOString().slice(0,16);}
window.mountSchoolsCalendarProgression=function(container,{url,key,token,getToken=()=>token,schoolId,roles,mode="calendar"}) {
 const origin=new URL(url);if(origin.protocol!=="https:"||!/^[a-z0-9]+\.supabase\.co$/.test(origin.hostname)||!/^sb_publishable_/.test(key)||!token||!/^[0-9a-f-]{36}$/i.test(schoolId))throw Error("A verified school session is required.");
 const ctrl=new AbortController(),signal=ctrl.signal,can=roles.some(r=>allowed.includes(r));
 container.replaceChildren();const root=add(container,"section"),view=add(root,"section");
 root.className=mode==="calendar"?"school-month-calendar":"school-progression-history";
 let generation=0, month=monthWindow(new Date()).start;
 async function api(table,select,filters={},method="GET",data){
  const u=new URL("/rest/v1/"+table,origin);u.searchParams.set("school_id","eq."+schoolId);if(select)u.searchParams.set("select",select);for(const [k,v] of Object.entries(filters))u.searchParams.set(k,v);
  const res=await fetch(u,{method,signal,headers:{apikey:key,Authorization:"Bearer "+await getToken(),"Content-Type":"application/json",Prefer:"return=representation"},body:data===undefined?undefined:JSON.stringify(data)});
  if(!res.ok){const reason=await res.json().catch(()=>({}));throw Error(reason.code==="23505"?"This student already has a recorded decision for that class.":res.status===401?"Your session expired. Sign in again.":"Couldn’t complete the request. Check the fields and your access.");}return res.json();
 }
 async function screen(which,focusShift){
  const g=++generation;const active=()=>g===generation&&!signal.aborted;view.replaceChildren();
  add(view,"h3",which==="calendar"?"School calendar":"Student progression and alumni");
  const hint=add(view,"p","Loading…");hint.setAttribute("role","status");
  try{
   if(which==="calendar"){
    const heading=add(view,"div");heading.className="row school-calendar-heading";
    const prev=add(heading,"button","Previous month"),caption=add(heading,"strong",new Intl.DateTimeFormat(undefined,{month:"long",year:"numeric"}).format(month)),next=add(heading,"button","Next month"),today=add(heading,"button","This month");
    caption.setAttribute("aria-live","polite");
    for(const [button,shift] of [[prev,-1],[next,1],[today,0]]){
     button.type="button";button.className="quiet";button.addEventListener("click",()=>{
      if(!active())return;
      month=shift?new Date(month.getFullYear(),month.getMonth()+shift,1):monthWindow(new Date()).start;
      void screen(which,shift);
     },{signal});
     if(focusShift===shift)button.focus();
    }
    const {start,end}=monthWindow(month),rows=[];
    for(let offset=0;active();){
     const batch=await api("school_calendar_events",eventCols,{starts_at:"lt."+end.toISOString(),ends_at:"gt."+start.toISOString(),order:"starts_at.asc,id.asc",limit:"100",offset:String(offset)});
     if(!active())return;
     if(!Array.isArray(batch))throw Error("Calendar results were not available.");
     rows.push(...batch);if(batch.length<100)break;offset+=batch.length;
    }
    if(!active())return;
    hint.textContent="Times use your device time zone. Select a date to see its events.";
    let editor, edit;
    if(can){editor=add(view,"form");const h=add(editor,"h4","Add calendar entry"),name=field(editor,"Event title","text"),from=field(editor,"Start","datetime-local"),to=field(editor,"End","datetime-local"),pub=field(editor,"Publish to school members","checkbox"),save=add(editor,"button","Save event"),cancel=add(editor,"button","Cancel edit");cancel.type="button";cancel.hidden=true;name.maxLength=120;let editing=null;
     edit=(r,date)=>{editing=r?.id||null;h.textContent=editing?"Edit calendar entry":"Add calendar entry";cancel.hidden=!editing;name.value=r?.title||"";const hour=(d,h)=>new Date(d.getFullYear(),d.getMonth(),d.getDate(),h);from.value=r?local(r.starts_at):date?local(hour(date,9)):"";to.value=r?local(r.ends_at):date?local(hour(date,10)):"";pub.checked=r?.published||false;if(editing||date)name.focus();};
     cancel.addEventListener("click",()=>edit(null),{signal});
     editor.addEventListener("submit",async e=>{e.preventDefault();save.disabled=true;try{const start=new Date(from.value),end=new Date(to.value);if(!(end>start))throw Error("End must be after start.");const attributes={title:name.value.trim(),starts_at:start.toISOString(),ends_at:end.toISOString(),published:pub.checked};const changed=editing?await api("school_calendar_events",eventCols,{id:"eq."+editing},"PATCH",attributes):await api("school_calendar_events",eventCols,{},"POST",{school_id:schoolId,...attributes});if(changed.length!==1)throw Error("Event was not saved.");if(active())screen(which);}catch(err){if(active())hint.textContent=err.message;}finally{save.disabled=false;}},{signal});
    }
    const grid=add(view,"div");grid.className="school-calendar-grid";
    const weekday=new Intl.DateTimeFormat(undefined,{weekday:"short"}),label=new Intl.DateTimeFormat(undefined,{dateStyle:"full"});
    for(let d=1;d<=7;d++){const cell=add(grid,"span",weekday.format(new Date(2026,5,d)));cell.className="school-calendar-weekday";}
    const dlg=add(view,"dialog");dlg.className="platform-dialog school-calendar-day";
    const dayTitle=add(dlg,"h4"),details=add(dlg,"div"),dismiss=add(dlg,"button","Close");
    dayTitle.id="school-calendar-day-title";dlg.setAttribute("aria-labelledby",dayTitle.id);
    dismiss.type="button";dismiss.className="quiet";dismiss.addEventListener("click",()=>dlg.close(),{signal});
    const currentDay=new Date().toDateString();
    for(const date of monthDays(month)){
     if(!date){const blank=add(grid,"span");blank.setAttribute("aria-hidden","true");continue;}
     const events=dayEvents(rows,date),day=add(grid,"button");
     day.type="button";day.className="school-calendar-cell"+(events.length?" has-events":"");
     day.setAttribute("aria-label",label.format(date)+", "+events.length+(events.length===1?" event":" events"));
     if(date.toDateString()===currentDay)day.setAttribute("aria-current","date");
     add(day,"strong",date.getDate());if(events.length)add(day,"span",events.length+(events.length===1?" event":" events"));
     day.addEventListener("click",()=>{
      if(!active())return;
      dayTitle.textContent=label.format(date);details.replaceChildren();
      if(!events.length)add(details,"p","No events on this date.");
      else {
       const list=add(details,"ul");
       for(const r of events){
        const item=add(list,"li");add(item,"strong",r.title);
        add(item,"p",formatDate(r.starts_at)+" to "+formatDate(r.ends_at)+(r.published?"":" · Draft"));
        if(can){const b=add(item,"button","Edit");b.type="button";b.className="quiet";b.addEventListener("click",()=>{dlg.close();edit(r);},{signal});}
       }
      }
      if(can){const b=add(details,"button","Add event on this date");b.type="button";b.className="action";b.addEventListener("click",()=>{dlg.close();edit(null,date);},{signal});}
      dlg.showModal();
     },{signal});
    }
   }else {
    const [rows,students,classes]=await Promise.all([api("school_student_progression",progressionCols,{order:"effective_day.desc",limit:"150"}),api("school_students","id,class_id,display_name,student_number",{order:"display_name.asc",limit:"200"}),api("school_classes","id,name,academic_year",{order:"academic_year.desc",limit:"200"})]);if(!active())return;
    hint.textContent="Progression records preserve historical classes. Recording a decision does not change enrollment.";
    const labels={promote:"Promotion recorded",retain:"Retention recorded",graduate:"Graduated",withdraw:"Withdrew"};
    if(can){const form=add(view,"form");add(form,"h4","Record a decision");const stu=field(form,"Student","select"),decision=field(form,"Decision","select"),target=field(form,"Destination class","select"),day=field(form,"Effective date","date");option(stu,"","Choose a student");for(const st of students)option(stu,st.id,st.display_name+" ("+st.student_number+")");for(const [k,v] of Object.entries(labels))option(decision,k,v);option(target,"","Choose a class");for(const c of classes)option(target,c.id,c.name+" · "+c.academic_year);
     function toggle(){target.required=decision.value==="promote";target.closest("p").hidden=!target.required;}toggle();decision.addEventListener("change",toggle,{signal});const save=add(form,"button","Record progression");
     form.addEventListener("submit",async e=>{e.preventDefault();save.disabled=true;try{const st=students.find(s=>s.id===stu.value);if(!st)throw Error("Select a student.");if(target.required&&target.value===st.class_id)throw Error("Choose a different destination class.");const changed=await api("school_student_progression",progressionCols,{},"POST",{school_id:schoolId,student_id:st.id,from_class_id:st.class_id,to_class_id:target.required?target.value:null,decision:decision.value,effective_day:day.value});if(changed.length!==1)throw Error("Decision was not recorded.");if(active())screen(which);}catch(err){if(active())hint.textContent=err.message;}finally{save.disabled=false;}},{signal});
    }
    const filter=field(view,"Show","select");option(filter,"all","All decisions");option(filter,"graduate","Graduates only");const items=add(view,"ul"),cls=id=>classes.find(c=>c.id===id);
    const draw=()=>{items.replaceChildren();const visible=rows.filter(r=>filter.value==="all"||r.decision===filter.value);if(!visible.length)add(items,"li","No records match.");for(const r of visible){const item=add(items,"li"),st=students.find(s=>s.id===r.student_id),old=cls(r.from_class_id),next=cls(r.to_class_id);add(item,"strong",(st?.display_name||"Student")+" · "+labels[r.decision]);add(item,"p",r.effective_day+" · "+(old?.name||"Previous class")+(next?" → "+next.name:""));}};
    filter.addEventListener("change",draw,{signal});draw();
   }
  }catch(e){if(active())hint.textContent=e.message;}
 }
 void screen(mode);
 return ()=>{ctrl.abort();root.remove();};
};
})();