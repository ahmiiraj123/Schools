import test from 'node:test';
import assert from 'node:assert/strict';
import {makeWebsiteEvent,scrollBucket,timeBucket,summarizeWebsiteEvents} from '../school-public-site-insights.mjs';
test('browser sends only allowlisted fields with explicit opt-in',()=>{
 assert.equal(makeWebsiteEvent({slug:'dsc',page:'home',event:'page_visit',consent:false}),null);
 assert.equal(makeWebsiteEvent({slug:'dsc',page:'home',event:'application_start',consent:true}),null);
 assert.equal(makeWebsiteEvent({slug:'dsc',page:'admissions',event:'application_submit',consent:true}),null);
 assert.deepEqual(makeWebsiteEvent({slug:'dsc',page:'admissions',event:'application_submit',consent:true,confirmed:true,ip:'hidden',name:'hidden'}),
  {p_slug:'dsc',p_page:'admissions',p_event:'application_submit',p_analytics_consent:true,p_bucket:null,p_submission_confirmed:true});
 assert.equal(makeWebsiteEvent({slug:'dsc',page:'home',event:'section_view',bucket:'private name',consent:true}),null);
});
test('time and scroll only send discrete categories',()=>{
 assert.equal(scrollBucket(49.99),'25');assert.equal(scrollBucket(113),'100');assert.equal(scrollBucket(5),null);
 assert.equal(timeBucket(15_000),'15-29s');assert.equal(timeBucket(61_000),'60s+');assert.equal(timeBucket(14_999),null);
});
test('report counts views separate from application attempts and receipt-confirmed events',()=>{
 const out=summarizeWebsiteEvents({metric_kind:'opted_in_browser_events',days:[{date:'2026-12-18',events:[
  {page:'home',event:'page_visit',count:11},{page:'admissions',event:'page_visit',count:3},{page:'admissions',event:'application_start',count:2},
  {page:'admissions',event:'application_submit',count:1},{page:'jobs',event:'scroll',bucket:'25',count:5},{page:'__proto__',event:'page_visit',count:1000}
 ]}]});
 assert.equal(out.totalViews,14);assert.equal(out.pages.admissions.application_start,2);assert.equal(out.pages.admissions.application_submit,1);
 assert.equal(out.pages.jobs.scroll['25'],5);
});
test('Owner dashboard renders the exact window, real funnel events and suppressed small cells',async()=>{
 const {mountOwnerWebsiteInsights}=await import('../school-public-site-insights.mjs');
 class El{
  constructor(tag){this.tag=tag;this.children=[];this.attributes={};this.ownerDocument={createElement:t=>new El(t)};}
  append(...n){this.children.push(...n);}
  replaceChildren(...n){this.children=n;}
  setAttribute(k,v){this.attributes[k]=v;}
  addEventListener(){}
 }
 const root=new El('main');
 const day='2026-12-18';
 await mountOwnerWebsiteInsights(root,{read:async()=>({metric_kind:'opted_in_browser_events',from:day,to:day,time_zone:'UTC',days:[{date:day,events:[
  {page:'home',event:'page_visit',count:23},{page:'jobs',event:'page_visit',count:11},
  {page:'admissions',event:'portal_visit',count:8},{page:'admissions',event:'application_start',count:3},
  {page:'admissions',event:'application_submit',count:1},{page:'jobs',event:'scroll',bucket:'75',count:7}
 ]}]})});
 const nodes=(n)=>[n,...n.children.flatMap(nodes)], out=nodes(root);
 assert.ok(out.some(n=>n.className==='site-stats-hero'));
 assert.ok(out.some(n=>n.textContent?.includes('18 Dec 2026')&&n.textContent.includes('UTC')));
 assert.ok(out.some(n=>n.textContent==='34'));
 assert.ok(out.some(n=>n.textContent==='Confirmed submit events'));
 assert.equal(out.filter(n=>n.textContent==='Fewer than 5').length,2);
 assert.equal(out.filter(n=>n.tag==='meter'&&['1','3'].includes(n.attributes.value)).length,0);
 assert.ok(out.some(n=>n.textContent==='75% of the page'));
});
test('Website Stats refresh preserves disclosure and ignores old loads and revoked scope',async()=>{
 const {mountOwnerWebsiteInsights}=await import('../school-public-site-insights.mjs');
 const walk=n=>[n,...n.children.flatMap(walk)];
 const doc={createElement:tag=>new El(tag)};
 class El{
  constructor(tag){this.tag=tag;this.children=[];this.attributes={};this.ownerDocument=doc;}
  get firstElementChild(){return this.children[0];}
  append(...n){this.children.push(...n);}
  replaceChildren(...n){this.children=n;}
  setAttribute(k,v){this.attributes[k]=v;}
  getAttribute(k){return this.attributes[k];}
  querySelectorAll(){return walk(this).filter(n=>n.tag==='details');}
  addEventListener(){}
  focus(){doc.activeElement=this;}
 }
 const root=new El('main'), day='2026-12-18';
 const report=count=>({metric_kind:'opted_in_browser_events',from:day,to:day,days:[{date:day,events:[{page:'home',event:'page_visit',count}]}]});
 let live=true,requests=0,complete;
 const view=await mountOwnerWebsiteInsights(root,{current:()=>live,read:async()=>++requests===1?report(11):new Promise(r=>{complete=r;})});
 const pending=view.refresh();
 const initial=root.querySelectorAll()[0];initial.open=true;initial.firstElementChild.focus();
 assert.equal(await view.refresh(report(42)),true);
 assert.equal(root.querySelectorAll()[0].open,true);
 assert.equal(doc.activeElement,root.querySelectorAll()[0].firstElementChild);
 complete(report(17));assert.equal(await pending,false);
 assert.ok(walk(root).some(x=>x.textContent==='42'));assert.ok(!walk(root).some(x=>x.textContent==='17'));
 assert.equal(await view.refresh(null),false);
 assert.ok(walk(root).some(x=>x.textContent==='42'));
 live=false;assert.equal(await view.refresh(report(77)),false);
 assert.ok(!walk(root).some(x=>x.textContent==='77'));
});
