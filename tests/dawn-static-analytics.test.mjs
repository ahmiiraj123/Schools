import {test} from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs/promises';
import {dawnAnalyticsPage,mountDawnStaticAnalytics} from '../school-dawn-static-analytics.mjs';
const base='https://schools-workspace-live.pages.dev', config={url:'https://rjtqpzdybheyvbobelml.supabase.co',key:'sb_publishable_synthetic'};
const defaultPath='/dawn-science-school-about';
test('exact static Dawn aliases boot analytics, not workspace, canonical or query routes',async()=>{
 for(const [suffix,page] of [['','home'],['-about','about'],['-branches','branches'],['-admissions','admissions'],['-jobs','jobs'],['-contact','contact']]){
  const path='/dawn-science-school'+suffix;
  assert.equal(dawnAnalyticsPage(path),page);assert.equal(dawnAnalyticsPage(path+'.html'),page);
  const html=await fs.readFile(new URL('..'+path+'.html',import.meta.url),'utf8');
  assert.match(html,/id="dawn-analytics"/);assert.match(html,/type="module" src="\.\/school-dawn-static-analytics\.mjs\?v=1"/);
 }
 for(const bad of ['/school/dsc/about','/app','/dawn-science-school-about.html?x=1','//dawn-science-school','/dawn-science-school-other'])assert.equal(dawnAnalyticsPage(bad),null);
});
test('mount checks origin, enable flag and path and never reads or writes before explicitly sent events',()=>{
 const fetched=[],mounts=[];
 const args={origin:base,path:defaultPath,config,mount:(_root,input)=>{mounts.push(input);return input;},fetchFn:(...a)=>fetched.push(a)};
 assert.equal(mountDawnStaticAnalytics({}, {...args,origin:'https://preview.invalid'}),null);
 assert.equal(mountDawnStaticAnalytics({}, {...args,path:'/school/dsc'}),null);
 assert.equal(mountDawnStaticAnalytics({}, {...args,config:{...config,websiteAnalyticsEnabled:false}}),null);
 const view=mountDawnStaticAnalytics({},args);assert.equal(mounts.length,1);assert.equal(view.slug,'dsc');assert.equal(view.page,'about');
 assert.equal(fetched.length,0);
 view.send({p_analytics_consent:false,p_event:'page_visit'});
 view.send({p_analytics_consent:true,p_event:'application_submit'});
 view.send({p_analytics_consent:true,p_event:'scroll',p_bucket:'private text'});
 assert.equal(fetched.length,0);
 view.send({p_analytics_consent:true,p_event:'page_visit',unexpected:'redacted'});
 const [url,request]=fetched[0];assert.match(url,/\/schools_record_dawn_static_site_event$/);
 assert.deepEqual(JSON.parse(request.body),{p_route:defaultPath,p_event:'page_visit',p_analytics_consent:true,p_bucket:null});
 assert.equal(request.credentials,'omit');assert.equal(request.referrerPolicy,'no-referrer');
});
