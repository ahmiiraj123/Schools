import {guardianAttendanceChildren} from './school-guardian-attendance.mjs?v=1';
const dayMs=86400000;
const clockNow=()=>globalThis.performance?.now()??Date.now();
export function guardianTimetableDayShift(value,amount){
 if(typeof value!=='string'||!/^\d{4}-\d{2}-\d{2}$/.test(value)||!Number.isInteger(amount))return null;
 const d=Date.parse(value+'T00:00:00Z');
 if(!Number.isFinite(d)||new Date(d).toISOString().slice(0,10)!==value)return null;
 const shifted=new Date(d+amount*dayMs);
 return Number.isFinite(+shifted)?shifted.toISOString().slice(0,10):null;
}
const validDay=value=>typeof value==='string'&&guardianTimetableDayShift(value,0)===value;
function localDay(instant,timeZone){
 const f=Object.fromEntries(new Intl.DateTimeFormat('en-CA',{timeZone,year:'numeric',month:'2-digit',day:'2-digit'}).formatToParts(instant).map(x=>[x.type,x.value]));
 return f.year+'-'+f.month+'-'+f.day;
}
export function guardianTimetableModel(data){
 const zone=data?.time_zone,server=Date.parse(data?.server_now);
 if(typeof zone!=='string'||!Number.isFinite(server)||!Array.isArray(data?.periods)||
   ![data.date,data.today,data.min_date,data.max_date].every(validDay)||
   !(data.min_date<=data.date&&data.date<=data.max_date&&data.min_date<=data.today&&data.today<=data.max_date)||
   localDay(server,zone)!==data.today||typeof data.rolling_active!=='boolean')throw Error('Invalid timetable.');
 const periods=data.periods.map(p=>({subject:p?.subject_name,className:p?.class_name,room:p?.room,
  start:Date.parse(p?.begins_at),end:Date.parse(p?.ends_at)}))
  .filter(p=>Number.isFinite(p.start)&&Number.isFinite(p.end)&&p.end>p.start&&localDay(p.start,zone)<=data.date&&localDay(p.end-1,zone)>=data.date)
  .sort((a,b)=>a.start-b.start||a.end-b.end);
 return {date:data.date,today:data.today,min:data.min_date,max:data.max_date,zone,server,running:data.rolling_active,periods};
}
export async function mountGuardianTimetable(root,{call,current=()=>true,errorText=()=> 'Try again.',clock=clockNow}){
 let generation=0,disposed=false,timer=null,children=[],chosen=null;
 const active=()=>!disposed&&current();
 const stop=()=>{if(timer!==null)clearInterval(timer);timer=null;};
 const cleanup=()=>{disposed=true;generation++;stop();};
 if(!active())return cleanup;
 const doc=root.ownerDocument;
 const el=(tag,label,cls)=>{const e=doc.createElement(tag);if(label!=null)e.textContent=label;if(cls)e.className=cls;return e;};
 const button=(label,press)=>{const b=el('button',label,'quiet');b.type='button';b.addEventListener('click',press);return b;};
 const heading=el('header',null,'card row'),childLabel=el('label','Child'),select=el('select'),status=el('p',null,'muted'),pane=el('section',null,'card stack');
 heading.hidden=true;childLabel.append(select);heading.append(childLabel);status.setAttribute('role','status');
 pane.setAttribute('aria-label','Linked child timetable');root.replaceChildren(heading,status,pane);
 const retryLinks=()=>button('Refresh linked children',()=>void loadChildren());
 async function draw(day=null,focused=null){
  if(!active()||!children.some(c=>c.id===chosen))return;
  stop();const run=++generation,id=chosen,child=children.find(c=>c.id===id);
  const live=()=>active()&&run===generation;
  status.textContent='Timetable for '+child.display_name;
  pane.replaceChildren(el('p','Loading timetable…','muted'));
  try{
   const data=guardianTimetableModel(await call('schools_guardian_timetable_day',{p_student_id:id,p_day:day}));
   if(!live())return;
   if(day&&day!==data.date)throw Error('Unexpected timetable date.');
   const fmt=new Intl.DateTimeFormat(undefined,{timeZone:'UTC',weekday:'long',day:'numeric',month:'long',year:'numeric'});
   const time=(value)=>new Intl.DateTimeFormat(undefined,{timeZone:data.zone,hour:'numeric',minute:'2-digit',...(localDay(value,data.zone)===data.date?{}:{weekday:'short'})}).format(value);
   const nav=el('form',null,'row timetable-day-nav'),label=el('label','Choose date'),field=el('input');field.type='date';
   field.value=data.date;field.min=data.min;field.max=data.max;field.required=true;label.append(field);
   const prev=button('Previous day',()=>void draw(guardianTimetableDayShift(data.date,-1),'prev')),
    next=button('Next day',()=>void draw(guardianTimetableDayShift(data.date,1),'next')),
    today=button('Today',()=>void draw(null,'today')),go=el('button','Go','quiet');
   prev.disabled=data.date<=data.min;next.disabled=data.date>=data.max;today.disabled=data.date===data.today;go.type='submit';
   nav.append(prev,today,label,go,next);nav.addEventListener('submit',e=>{
    e.preventDefault();if(!live())return;
    if(validDay(field.value)&&field.value>=data.min&&field.value<=data.max)void draw(field.value,'date');
    else{status.textContent='Choose a date within 30 days of today.';field.focus();}
   });
   const title=el('header',null,'timetable-today-heading');title.append(el('h2',data.date===data.today?'Today':fmt.format(new Date(data.date+'T00:00:00Z'))),
    el('p',(data.date===data.today?fmt.format(new Date(data.date+'T00:00:00Z'))+' · ':'')+data.zone,'muted'));
   const widgets=[];
   if(!data.running)widgets.push(el('p','No active timetable for this child.','muted'));
   else if(!data.periods.length)widgets.push(el('p',data.date<data.today?'No verified schedule history for this date.':'No published periods for this date.','muted'));
   const marks=[];
   if(data.running&&data.periods.length){
    const periods=el('ul',null,'timetable-today-periods');
    for(const p of data.periods){
     const item=el('li',null,'timetable-today-period'),info=el('div'),timing=el('div'),badge=el('span');
     info.append(el('strong',p.subject||'Subject'),el('small',[p.className,p.room?'Room '+p.room:'Room not assigned'].filter(Boolean).join(' · '),'muted'));
     timing.append(el('span',time(p.start)+' – '+time(p.end)),badge);
     item.append(info,timing);periods.append(item);marks.push({badge,p});
    }
    widgets.push(periods);
   }
   pane.replaceChildren(title,nav,...widgets);
   const observed=clock(),repaint=()=>{
    if(!live())return;
    const now=data.server+Math.max(0,clock()-observed);
    if(data.date===data.today&&localDay(now,data.zone)!==data.today){void draw();return;}
    for(const {badge,p} of marks){
     const started=now>=p.start,finished=now>=p.end;
     badge.textContent=finished?'Finished':started?'In progress':'Upcoming';
     badge.className=started&&!finished?'badge green':'badge';
    }
   };
   repaint();
   if(data.date===data.today){
    const tick=setInterval(()=>{if(live())repaint();else clearInterval(tick);},30000);
    tick?.unref?.();timer=tick;
   }
   if(focused){const target={prev,next,today,date:field}[focused];(target?.disabled?field:target)?.focus();}
  }catch(e){
   if(!live())return;
   if(e?.code==='42501'||e?.status===403){
    generation++;stop();children=[];chosen=null;heading.hidden=true;select.replaceChildren();
    status.textContent='Timetable for this child is no longer available.';pane.replaceChildren(retryLinks());
   }else{
    status.textContent='Could not load this day. '+errorText(e);pane.replaceChildren(button('Retry',()=>void draw(day)));
   }
  }
 }
 async function loadChildren(){
  if(!active())return;
  stop();const run=++generation;heading.hidden=true;status.textContent='Loading verified links…';pane.replaceChildren();
  try{
   const rows=await call('schools_guardian_attendance_children',{});
   if(!active()||run!==generation)return;
   children=guardianAttendanceChildren(rows);
   if(!children.length){chosen=null;status.textContent='No verified child accounts are linked to this school.';return;}
   select.replaceChildren(...children.map(c=>{const option=el('option',c.display_name);option.value=c.id;return option;}));
   chosen=children.some(c=>c.id===chosen)?chosen:children[0].id;
   select.value=chosen;heading.hidden=children.length===1;
   await draw();
  }catch(e){
   if(active()&&run===generation){status.textContent='Could not load verified links.';pane.replaceChildren(retryLinks());}
  }
 }
 select.addEventListener('change',()=>{
  if(!active()||select.value===chosen||!children.some(c=>c.id===select.value))return;
  chosen=select.value;void draw();
 });
 await loadChildren();return cleanup;
}
