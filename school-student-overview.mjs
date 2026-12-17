import {overviewBars,resultPercent} from './school-overview-bars.mjs?v=1';
const stamp=value=>typeof value==='string'?Date.parse(value):NaN;
const statuses={pass:'Pass',fail:'Fail',missed:'Missed',not_attempted:'Fail · Not attempted',graded:'Graded',not_recorded:'Not recorded',excused:'Excused'};
const pretty=new Intl.NumberFormat('en-GB',{maximumFractionDigits:1});
const number=value=>typeof value==='number'||typeof value==='string'&&value.trim()?Number(value):NaN;

export async function mountStudentOverview(root,{current,loadToday,loadLearning,loadResults,loadAttendance,go,errorText=()=>''}){
 if(!current())return;
 const doc=root.ownerDocument;
 const el=(tag,text='',cls='')=>{const n=doc.createElement(tag);n.textContent=text;if(cls)n.className=cls;return n;};
 const grid=el('div','','student-overview-grid');
 function list(rows){
  const group=el('ul','','student-overview-list');
  for(const [title,detail,chip] of rows){const item=el('li');item.append(el('strong',title),el('div',detail,'muted'));if(chip)item.append(el('span',chip,'student-overview-chip'));group.append(item);}
  return group;
 }
 function card(title,target,shortcut,loader,render){
  const section=el('section','','card stack student-overview-card'),body=el('div','','stack'),link=el('button',shortcut,'quiet');
  body.setAttribute('aria-live','polite');link.type='button';link.addEventListener('click',()=>{if(current())go(target);});
  section.append(el('h2',title),body,link);grid.append(section);
  let run=0;
  async function load(){
   const revision=++run,active=()=>current()&&run===revision;
   if(!active())return;
   body.replaceChildren(el('p','Loading…','muted'));
   try{const data=await loader();if(active())body.replaceChildren(render(data));}
   catch(e){
    if(!active())return;
    const feedback=el('p',errorText(e)||'Unable to load this section.','note warn');
    const retry=el('button','Retry '+title.toLowerCase(),'quiet');retry.type='button';retry.addEventListener('click',()=>{if(active())void load();});
    body.replaceChildren(feedback,retry);
   }
  }
  return load;
 }
 const timetable=card('Today’s timetable','Timetable','Open timetable',loadToday,data=>{
  if(!Array.isArray(data?.periods)||typeof data.time_zone!=='string'||!Number.isFinite(stamp(data.server_now)))throw Error('Invalid timetable response');
  if(data.rolling_active===false)return el('p','No active timetable in your view.','muted');
  const timed=new Intl.DateTimeFormat('en-GB',{timeZone:data.time_zone,hour:'2-digit',minute:'2-digit'});
  const now=stamp(data.server_now);
  const all=data.periods.map(p=>({p,start:stamp(p?.begins_at),end:stamp(p?.ends_at)})).filter(x=>Number.isFinite(x.start)&&x.end>x.start).sort((a,b)=>a.start-b.start);
  const remaining=all.filter(x=>x.end>now);
  if(!all.length)return el('p','No periods are scheduled for today.','muted');
  const panel=el('div','','stack'),chart=el('div');
  chart.innerHTML=overviewBars('Today’s lesson progress',[['Finished',all.length-remaining.length,'present'],['Remaining',remaining.length]],{maximum:all.length});
  panel.append(chart);
  if(!remaining.length){panel.append(el('p','All '+all.length+' of today’s periods have finished.','muted'));return panel;}
  panel.append(list(remaining.slice(0,3).map(({p,start,end},index)=>[
   p.subject_name||'Scheduled period',[timed.format(start)+' – '+timed.format(end),p.room?'Room '+p.room:null,start<=now?'In progress':null].filter(Boolean).join(' · '),index===0&&start>now?'Next lesson':null
  ])));return panel;
 });
 const learning=card('Upcoming work','Learning','Open learning',loadLearning,rows=>{
  if(!Array.isArray(rows))throw Error('Invalid learning response');
  const now=Date.now(),today=new Date(now).toDateString(),dueFormat=new Intl.DateTimeFormat('en-GB',{dateStyle:'medium',timeStyle:'short'});
  const tasks=rows.filter(r=>r?.published===true&&stamp(r.due_at)>=now).sort((a,b)=>stamp(a.due_at)-stamp(b.due_at));
  if(!tasks.length)return el('p','No published work with an upcoming deadline.','muted');
  return list(tasks.slice(0,3).map(r=>[r.title||'Untitled task',(r.submission_type==='quiz'?'Quiz · ':'')+'Due '+dueFormat.format(stamp(r.due_at)),new Date(r.due_at).toDateString()===today?'Due today':null]));
 });
 const results=card('Latest assessment','My performance','View my performance',loadResults,rows=>{
  if(!Array.isArray(rows))throw Error('Invalid assessment response');
  const r=rows.find(r=>r&&Object.hasOwn(statuses,r.status));
  if(!r)return el('p','No assessment result has been recorded yet.','muted');
  const p=number(r.marks),max=number(r.max_marks);
  const score=['pass','fail','graded'].includes(r.status)&&Number.isFinite(p)&&Number.isFinite(max)&&p>=0&&max>0&&p<=max?pretty.format(p)+' / '+pretty.format(max):null;
  const panel=el('div','','stack');
  panel.append(list([[r.title||'Assessment',[statuses[r.status],score,r.subject_name].filter(Boolean).join(' · ')]]));
  const pct=resultPercent(r);
  if(pct!==null){const chart=el('div');chart.innerHTML=overviewBars('Latest assessment score',[['Score',pct]],{maximum:100,suffix:'%'});panel.append(chart);}
  return panel;
 });
 const attendance=card('This month’s attendance','Attendance','Open attendance',loadAttendance,data=>{
  if(!data||!Object.hasOwn(data,'attendance_percent'))throw Error('Invalid attendance response');
  const amount=data.attendance_percent;
  if(amount===null)return el('p','No attendance counted this month yet.','muted');
  if(typeof amount!=='number'||!Number.isFinite(amount)||amount<0||amount>100)throw Error('Invalid attendance percentage');
  const summary=el('div','','student-overview-attendance');
  const meter=el('meter','','student-overview-meter');meter.min=0;meter.max=100;meter.value=amount;meter.setAttribute('aria-label','This month’s attendance percentage');
  summary.append(el('strong',pretty.format(amount)+'%','attendance-rate-value'),meter,el('p','Present and late days count as attended.','muted'));return summary;
 });
 root.replaceChildren(grid);
 return Promise.allSettled([timetable(),learning(),results(),attendance()]);
}
