const views=[['upcoming','Upcoming'],['past','Past appointments']];
const marks={confirmed:'Confirmed',requested:'Pending approval',declined:'Declined',cancelled:'Cancelled'};
const batch=25;
const stamp=value=>typeof value==='string'?Date.parse(value):NaN;

export async function mountTeacherAppointments(root,{current,call}){
 if(!current())return;
 const doc=root.ownerDocument;
 const el=(tag,message='',cls='')=>{
  const n=doc.createElement(tag);n.textContent=message;if(cls)n.className=cls;return n;
 };
 const button=(label,handler)=>{
  const n=el('button',label,'quiet');n.type='button';
  n.addEventListener('click',()=>{if(current())handler();});return n;
 };
 const shell=el('div','','student-overview-vision');
 const stylesheet=el('link');stylesheet.rel='stylesheet';stylesheet.href='./school-student-overview-style.css?v=1';
 const tabs=el('nav','','row');tabs.setAttribute('aria-label','Appointment views');
 const panel=el('section','','card stack student-overview-card');
 panel.setAttribute('aria-label','My Appointments');
 const header=el('header','','student-overview-card-header'),copy=el('div');
 copy.append(el('p','Family meetings','student-overview-card-eyebrow'),el('h2','My Appointments'));
 header.append(copy);
 const heading=el('h3'),body=el('div','','stack');
 body.setAttribute('aria-live','polite');panel.append(header,tabs,heading,body);
 shell.append(panel);root.replaceChildren(stylesheet,shell);
 let view='upcoming',offset=0,run=0;
 const nav=new Map(views.map(([id,label])=>{
  const item=button(label,()=>{if(view!==id)void load(id,0);});tabs.append(item);return [id,item];
 }));
 async function load(next,from){
  if(!current())return;
  view=next;offset=from;
  const revision=++run,active=()=>current()&&revision===run;
  for(const [key,item] of nav)item.setAttribute('aria-pressed',String(key===view));
  heading.textContent=next==='past'?'Past appointments':'Upcoming appointments';
  body.setAttribute('aria-busy','true');
  body.replaceChildren(el('p','Loading appointments…','muted'));
  try{
   const data=await call(next,from);
   if(!active())return;
   if(!Array.isArray(data?.appointments)||typeof data.time_zone!=='string'||!Number.isFinite(stamp(data.server_now)))throw Error('Invalid appointments');
   const clock=new Intl.DateTimeFormat('en-GB',{timeZone:data.time_zone,weekday:'short',day:'numeric',month:'short',year:'numeric',hour:'2-digit',minute:'2-digit',hourCycle:'h23'});
   const rows=data.appointments.filter(r=>r&&Object.hasOwn(marks,r.status)&&Number.isFinite(stamp(r.starts_at)));
   const list=el('ul','','student-overview-list');
   for(const item of rows){
    const row=el('li'),start=stamp(item.starts_at),when=el('time',clock.format(start)+' · School time','muted');
    when.dateTime=item.starts_at;
    const state=item.status==='requested'&&next==='past'?'Not confirmed':marks[item.status];
    const name=typeof item.student_name==='string'&&item.student_name.trim()?item.student_name:'Student appointment';
    const date=el('div');date.append(when);
    row.append(el('strong',name),el('span',state,'student-overview-chip'),date);
    list.append(row);
   }
   body.replaceChildren(rows.length?list:el('p',next==='past'?'No past appointments.':'No upcoming appointments.','muted'));
   if(from>0||data.has_more===true){
    const page=el('nav','','row');page.setAttribute('aria-label','Appointment pages');
    if(from>0)page.append(button('Previous page',()=>{if(active())void load(next,Math.max(0,offset-batch));}));
    if(data.has_more===true)page.append(button(next==='past'?'Older':'More upcoming',()=>{if(active())void load(next,offset+batch);}));
    body.append(page);
   }
  }catch{
   if(active())body.replaceChildren(el('p','Could not load appointments.','note warn'),
    button('Try again',()=>{if(active())void load(next,from);}));
  }finally{if(active())body.setAttribute('aria-busy','false');}
 }
 await load(view,offset);
}
