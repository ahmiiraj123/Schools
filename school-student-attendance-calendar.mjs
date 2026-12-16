const statuses={
 present:{label:'Present',short:'Present',bg:'#dcfce7',ink:'#14532d',border:'#86d39e'},
 absent:{label:'Absent',short:'Absent',bg:'#fee2e2',ink:'#7f1d1d',border:'#f5a8a8'},
 excused:{label:'Excused / approved leave',short:'Excused',bg:'#ede9fe',ink:'#4c1d95',border:'#c6b4f2'},
 late:{label:'Late',short:'Late',bg:'#fef3c7',ink:'#78350f',border:'#e0bf65'},
 unmarked:{label:'Unmarked',short:'Unmarked',bg:'#f1f5f9',ink:'#334155',border:'#cbd5e1'},
 future:{label:'Future',short:'Future',bg:'#f8fafc',ink:'#526277',border:'#e2e8f0'}
};
const weekdayLabels=['Monday','Tuesday','Wednesday','Thursday','Friday','Saturday','Sunday'];
const dateOk=v=>typeof v==='string'&&/^\d{4}-\d{2}-\d{2}$/.test(v)&&v>='0001-01-01'&&Number.isFinite(Date.parse(v))&&new Date(v).toISOString().slice(0,10)===v;
const monthOk=v=>typeof v==='string'&&/^\d{4}-\d{2}$/.test(v)&&dateOk(v+'-01');
const utcDate=v=>new Date(v+'T00:00:00Z');
const monthLabel=new Intl.DateTimeFormat(undefined,{month:'long',year:'numeric',timeZone:'UTC'});
const dayLabel=new Intl.DateTimeFormat(undefined,{weekday:'long',day:'numeric',month:'long',year:'numeric',timeZone:'UTC'});
const gridStyle='display:grid;grid-template-columns:repeat(7,minmax(0,1fr));gap:clamp(.15rem,1vw,.5rem);margin:0;padding:0';

export function calendarMonthShift(month,amount){
 if(!monthOk(month)||!Number.isInteger(amount))return null;
 const d=utcDate(month+'-01');d.setUTCMonth(d.getUTCMonth()+amount);
 const result=d.toISOString().slice(0,7);
 return monthOk(result)?result:null;
}
export function studentCalendarCells(month,days,today){
 if(!monthOk(month)||!dateOk(today)||!Array.isArray(days))return [];
 const first=utcDate(month+'-01'),next=new Date(first);next.setUTCMonth(first.getUTCMonth()+1);
 const total=Math.round((next-first)/86400000),weekday=(first.getUTCDay()+6)%7,byDate=new Map();
 for(const row of days){
  if(dateOk(row?.date)&&row.date.slice(0,7)===month&&Object.hasOwn(statuses,row.status))byDate.set(row.date,row.status);
 }
 return [...Array(weekday).fill(null),...Array.from({length:total},(_,index)=>{
  const date=month+'-'+String(index+1).padStart(2,'0');
  const mark=byDate.get(date);
  return {date,number:index+1,status:date>today?'future':mark==='future'||!mark?'unmarked':mark};
 })];
}

export async function mountStudentAttendanceCalendar(root,{rpc,current=()=>true,errorText=()=> 'Try again.'}){
 const doc=root.ownerDocument??document;
 const node=(tag,value,cls)=>{const el=doc.createElement(tag);if(value!=null)el.textContent=String(value);if(cls)el.className=cls;return el;};
 const attr=(el,rows)=>{for(const [key,value] of Object.entries(rows))el.setAttribute(key,value);return el;};
 const button=(label,fn,type='button')=>{const b=node('button',label,'quiet');b.type=type;if(fn)b.addEventListener('click',fn);return b;};
 const note=(message,error=false)=>attr(node('p',message,error?'note warn':'muted'),{role:error?'alert':'status'});
 const style=(el,value)=>attr(el,{style:value});
 let generation=0,month=null,currentMonth=null;
 async function show(target=null,focus=null){
  if(!current())return;
  const run=++generation,active=()=>generation===run&&current();
  const shell=node('div',null,'stack student-attendance-calendar'),heading=node('h2','Attendance calendar');
  const message=note('Loading monthly attendance…'),body=node('section',null,'stack');
  function toolbar(displayMonth){
   const controls=node('form',null,'row student-attendance-calendar-nav');
   const previous=calendarMonthShift(displayMonth,-1),next=calendarMonthShift(displayMonth,1);
   const goBack=button('Previous month',()=>{if(active()&&previous)void show(previous,'back');});
   const goNext=button('Next month',()=>{if(active()&&next&&next<=currentMonth)void show(next,'next');});
   goBack.disabled=!previous;goNext.disabled=!next||next>currentMonth;
   const label=node('label','Choose month'),field=node('input');field.type='month';field.required=true;
   field.max=currentMonth;field.min='0001-01';field.value=displayMonth;label.append(field);
   controls.append(goBack,label,button('Go',null,'submit'),goNext);
   controls.addEventListener('submit',event=>{
    event.preventDefault();if(!active())return;
    if(monthOk(field.value)&&field.value<=currentMonth)void show(field.value,'month');
    else{message.textContent='Choose a valid month no later than '+monthLabel.format(utcDate(currentMonth+'-01'))+'.';field.focus();}
   });
   return {controls,back:goBack,next:goNext,month:field};
  }
  shell.append(heading,...(currentMonth&&month?[toolbar(target??month).controls]:[]),message,body);root.replaceChildren(shell);
  try{
   const data=await rpc('schools_my_attendance_summary',{p_period:'month',p_anchor:target?target+'-01':null});
   if(!active())return;
   const selected=dateOk(data?.start_date)&&data.start_date.slice(0,7);
   if(data?.period!=='month'||!selected||!dateOk(data?.today)||!Array.isArray(data?.days)||target&&target!==selected)throw new Error('Invalid monthly attendance');
   currentMonth=data.today.slice(0,7);month=selected;
   const nav=toolbar(month);shell.replaceChildren(heading,nav.controls,message,body);
   if(focus) (nav[focus]?.disabled?nav.month:nav[focus])?.focus();
   const title=monthLabel.format(utcDate(month+'-01')),cells=studentCalendarCells(month,data.days,data.today);
   message.textContent='Attendance for '+title+' · school time zone: '+(data.time_zone||'UTC')+'.';
   const summary=node('div',null,'row');
   for(const status of ['present','absent','late','excused','unmarked']){
    const n=data[status];if(Number.isInteger(n)&&n>=0)summary.append(node('span',statuses[status].short+' '+n,'badge'));
   }
   const heads=style(node('div',null,'student-attendance-weekdays'),gridStyle);
   for(const name of weekdayLabels)heads.append(attr(node('abbr',name.slice(0,3)),{title:name,'aria-label':name}));
   const calendar=style(attr(node('ol',null,'student-attendance-days'),{role:'list','aria-label':title+' attendance'}),gridStyle+';list-style:none');
   for(const cell of cells){
    if(!cell){calendar.append(attr(node('li'),{'aria-hidden':'true'}));continue;}
    const model=statuses[cell.status],item=attr(node('li',null,'student-attendance-day'),{'data-status':cell.status,'aria-label':dayLabel.format(utcDate(cell.date))+': '+model.label});
    if(cell.date===data.today)item.setAttribute('aria-current','date');
    if(cell.status==='future')item.setAttribute('aria-disabled','true');
    style(item,'display:grid;align-content:start;gap:.15rem;min-width:0;padding:clamp(.15rem,1vw,.4rem);border:1px '+(cell.status==='future'?'dashed':'solid')+' '+model.border+';border-radius:.45rem;background:'+model.bg+';color:'+model.ink+';'+(cell.date===data.today?'outline:2px solid #3371bf;outline-offset:-1px;':''));
    item.append(attr(node('time',cell.number),{datetime:cell.date}),style(node('span',model.short),'font-size:clamp(.54rem,1.7vw,.74rem);overflow-wrap:anywhere'));
    calendar.append(item);
   }
   const legend=attr(node('div',null,'row student-attendance-legend'),{'aria-label':'Attendance legend'});
   for(const model of Object.values(statuses))legend.append(style(node('span',model.label,'badge'),'background:'+model.bg+';color:'+model.ink+';border:1px solid '+model.border));
   body.append(summary,heads,calendar,legend);
  }catch(error){if(active()){message.textContent='Could not load the attendance calendar. '+errorText(error);message.setAttribute('role','alert');body.append(button('Retry',()=>{if(active())void show(target,focus);}));}}
 }
 await show();
}
