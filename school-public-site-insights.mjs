const pages=['home','about','branches','admissions','jobs','contact'];
const sections={home:['welcome','highlights'],about:['mission','values'],branches:['overview','visits'],admissions:['steps','requirements'],jobs:['working_here','application_process'],contact:['enquiries','visiting']};
const funnel=['portal_visit','application_start','application_submit'];
const events=['page_visit','scroll','active_time','section_view',...funnel];
const buckets={scroll:['25','50','75','100'],active_time:['15-29s','30-59s','60s+']};
const pretty=k=>k.replaceAll('_',' ').replace(/^./,a=>a.toUpperCase());
export const scrollBucket=x=>x>=99?'100':x>=75?'75':x>=50?'50':x>=25?'25':null;
export const timeBucket=x=>x>=60000?'60s+':x>=30000?'30-59s':x>=15000?'15-29s':null;
export function makeWebsiteEvent({slug,page,event,consent,bucket=null,confirmed=false}={}){
 if(consent!==true||typeof slug!=='string'||slug.length>80||!(/^[a-z0-9]+(-[a-z0-9]+)*$/).test(slug)||!pages.includes(page)||!events.includes(event))return null;
 if(funnel.includes(event)&&!['admissions','jobs'].includes(page))return null;
 if(event==='application_submit'&&confirmed!==true)return null;
 const allowed=event==='section_view'?sections[page]:buckets[event];
 if(allowed?!allowed.includes(bucket):bucket!==null)return null;
 return {p_slug:slug,p_page:page,p_event:event,p_analytics_consent:true,p_bucket:bucket,p_submission_confirmed:event==='application_submit'?true:null};
}
export function summarizeWebsiteEvents(report){
 if(report?.metric_kind!=='opted_in_browser_events'||!Array.isArray(report.days))throw new Error('Website stats unavailable');
 const summary={totalViews:0,pages:Object.fromEntries(pages.map(p=>[p,{page_visit:0,portal_visit:0,application_start:0,application_submit:0,scroll:{},active_time:{},section_view:{}}]))};
 for(const day of report.days.slice(0,30)){
  if(!/^\d{4}-\d{2}-\d{2}$/.test(day?.date??'')||!Array.isArray(day.events))continue;
  for(const row of day.events.slice(0,160)){
   const {page,event,bucket,count}=row??{};
   if(!pages.includes(page)||!events.includes(event)||!Number.isSafeInteger(count)||count<0)continue;
   if(funnel.includes(event)&&!['admissions','jobs'].includes(page))continue;
   const target=summary.pages[page],allowed=event==='section_view'?sections[page]:buckets[event];
   if(allowed){if(allowed.includes(bucket))target[event][bucket]=(target[event][bucket]??0)+count;}
   else{target[event]+=count;if(event==='page_visit')summary.totalViews+=count;}
  }
 }
 return summary;
}

export function mountPublicSiteInsights(root,{slug,page,send}={}){
 const doc=root.ownerDocument,win=doc.defaultView;
 const key='school-website-analytics-choice:'+slug,controller=new AbortController(),opts={signal:controller.signal,passive:true};
 const el=(tag,text)=>{const n=doc.createElement(tag);n.textContent=text;return n;};
 let consent=false,fired=false,hidden=false,depth=0,active=0,lastActive=0,started=0,timer,observer;
 const observed=new Set();
 const pref=el('section','');pref.className='website-insights-choice';pref.setAttribute('aria-label','Website analytics preference');
 const help=el('p','Allow anonymous website analytics? This counts page visits, scrolling and time. It does not collect names or form answers.');
 const yes=el('button','Allow analytics'),no=el('button','No thanks'),edit=el('button','Analytics preferences');
 for(const n of [yes,no,edit])n.type='button';
 const sendEvent=(event,bucket=null,confirmed=false)=>{
  const data=makeWebsiteEvent({slug,page,event,consent,bucket,confirmed});if(!data)return;
  void Promise.resolve().then(()=>{if(consent)return send(data);}).catch(()=>{});
 };
 const state=()=>{if(!consent||doc.visibilityState!=='visible'||doc.hasFocus?.()===false)return;const now=performance.now();
  if(started)active+=Math.max(0,Math.min(1000,now-started,30_000-(started-lastActive)));
  started=now;};
 function measure(){
  if(!consent)return;
  const available=doc.documentElement.scrollHeight-win.innerHeight;
  if(available>0)depth=Math.max(depth,100*win.scrollY/available);
 }
 function accept(){
  consent=true;const now=performance.now();lastActive=started=now;
  if(!fired){fired=true;sendEvent('page_visit');}
  if(!timer)timer=win.setInterval(state,1000);
  if(win.IntersectionObserver&&!observer){
   observer=new win.IntersectionObserver(entries=>{if(!consent||doc.visibilityState!=='visible')return;
    for(const item of entries){const k=item.target.dataset.analyticsSection;
     if(item.isIntersecting&&!observed.has(k)&&sections[page]?.includes(k)){observed.add(k);sendEvent('section_view',k);}
    }
   },{threshold:.5});
   for(const s of root.querySelectorAll('[data-analytics-section]'))observer.observe(s);
  }
 }
 function choose(value){
  try{win.localStorage.setItem(key,value);}catch{}
  if(value==='yes')accept();
  else{consent=false;started=active=depth=0;if(timer){win.clearInterval(timer);timer=null;}if(observer){observer.disconnect();observer=null;}}
  pref.replaceChildren(edit);
 }
 yes.addEventListener('click',()=>choose('yes'));no.addEventListener('click',()=>choose('no'));
 edit.addEventListener('click',()=>{pref.replaceChildren(help,yes,no);yes.focus();});
 for(const name of ['pointerdown','touchstart','keydown','scroll'])win.addEventListener(name,()=>{lastActive=performance.now();if(name==='scroll')measure();},opts);
 doc.addEventListener('visibilitychange',()=>{started=0;},opts);
 win.addEventListener('pagehide',()=>{
  if(!hidden&&consent){
   hidden=true;
   const scroll=scrollBucket(depth),time=timeBucket(active);
   if(scroll)sendEvent('scroll',scroll);
   if(time)sendEvent('active_time',time);
  }
 },opts);
 let prior=null;try{prior=win.localStorage.getItem(key);}catch{}
 if(prior==='yes'){accept();pref.append(edit);}
 else if(prior==='no')pref.append(edit);
 else pref.append(help,yes,no);
 root.append(pref);
 return {portalVisit:()=>sendEvent('portal_visit'),applicationStart:()=>sendEvent('application_start'),applicationSubmit:confirmed=>sendEvent('application_submit',null,confirmed===true),
  close(){consent=false;controller.abort();if(timer)win.clearInterval(timer);observer?.disconnect();pref.remove();}};
}

export async function mountOwnerWebsiteInsights(root,{read,current=()=>true}){
 const doc=root.ownerDocument;
 const el=(tag,text,parent)=>{const n=doc.createElement(tag);n.textContent=text??'';parent?.append(n);return n;};
 const status=el('p','Loading website stats…',root);status.setAttribute('role','status');
 try{
  const report=await read();if(!current())return;
  const data=summarizeWebsiteEvents(report);
  root.replaceChildren();
  el('p','Counts from browsers that allowed analytics. Page views are not a count of unique people. Applications below are not an official admissions register.',root);
  const h=el('h2',data.totalViews.toLocaleString()+' page views',root);
  if(report.from&&report.to)el('p',report.from+' to '+report.to+' (UTC)',root);
  const table=el('table',null,root);table.className='table';
  el('caption','Opted-in website activity by page',table);
  const headings=el('tr',null,el('thead',null,table));
  for(const label of ['Page','Views','Portal opened','Application started','Submit events']){const th=el('th',label,headings);th.scope='col';}
  const body=el('tbody',null,table);
  for(const page of pages){
   const row=el('tr',null,body),v=data.pages[page],label=el('th',pretty(page),row);label.scope='row';
   for(const metric of ['page_visit',...funnel])el('td',funnel.includes(metric)&&!['admissions','jobs'].includes(page)?'—':v[metric].toLocaleString(),row);
   const details=el('details',null,root);el('summary',pretty(page)+' engagement',details);
   for(const group of ['scroll','active_time','section_view']){
    const dl=el('dl',null,details);el('p',pretty(group),details);
    for(const [bucket,count] of Object.entries(v[group])){el('dt',pretty(bucket),dl);el('dd',count.toLocaleString(),dl);}
    if(!dl.childNodes.length)el('p','No reported events yet.',details);
   }
  }
 }catch{if(current())status.textContent='Website stats could not be loaded. Refresh the page to try again.';}
}
