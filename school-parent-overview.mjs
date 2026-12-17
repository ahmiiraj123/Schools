import {overviewBars,resultPercent} from './school-overview-bars.mjs?v=1';
const names={present:'Present',late:'Late',absent:'Absent',excused:'Excused',unmarked:'Unmarked'};
export async function mountParentOverview(root,{current,loadRoster,loadResults,go}){
 if(!current())return;
 const doc=root.ownerDocument;
 const el=(tag,value='',cls='')=>{const n=doc.createElement(tag);n.textContent=value;if(cls)n.className=cls;return n;};
 root.replaceChildren(el('p','Loading linked students…','muted'));
 try{
  const data=await loadRoster();
  if(!current())return;
  if(!Array.isArray(data?.roster))throw Error('Missing attendance');
  if(!data.roster.length){root.replaceChildren(el('p','No linked students in this view.','overview-empty'));return;}
  const status=new Map(Object.keys(names).map(key=>[key,0]));
  for(const row of data.roster)if(status.has(row.status))status.set(row.status,status.get(row.status)+1);
  const chart=el('section','','card overview-panel');
  chart.append(el('h2','Attendance today (UTC)'));
  const bars=el('div');bars.innerHTML=overviewBars('Linked students’ attendance',[...status].map(([key,count])=>[names[key],count,key]));chart.append(bars);
  if(data.has_more)chart.append(el('p','Showing the first 10 linked students.','muted'));
  const grid=el('div','','student-overview-grid');
  const cards=data.roster.map(child=>{
   const section=el('section','','card overview-panel');
   const state=el('p','Loading latest published marks…','muted');
   section.append(el('h2',child.display_name||'Linked student'),el('p','Attendance today: '+(names[child.status]??'Not available'),'muted'),state);
   grid.append(section);return [child,section,state];
  });
  const nav=el('button','Open attendance','quiet');nav.type='button';nav.addEventListener('click',()=>{if(current())go('Attendance');});
  root.replaceChildren(chart,grid,nav);
  await Promise.allSettled(cards.map(async ([child,section,state])=>{
   try {
    const rows=await loadResults(child.student_id); if(!current())return;
    if(!Array.isArray(rows))throw Error('Missing results');
    const scores=rows.map(r=>[r.title||'Assessment',resultPercent(r)]).filter(([,score])=>score!==null).slice(0,4);
    if(!scores.length){state.textContent='No published marks yet.';return;}
    state.textContent='Recent published marks';
    const chart=el('div');chart.innerHTML=overviewBars('Recent published marks',scores,{maximum:100,suffix:'%'});section.append(chart);
   } catch {if(current())state.textContent='Results could not load.';}
  }));
 }catch {if(current())root.replaceChildren(el('p','Linked students could not load. Refresh to try again.','note warn'));}
}
