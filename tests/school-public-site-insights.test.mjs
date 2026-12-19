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
