import assert from 'node:assert/strict';
import fs from 'node:fs/promises';
import {test} from 'node:test';

const root=new URL('../',import.meta.url);
const browser=process.env.PLAYWRIGHT_MODULE??'playwright';
const fixture=String.raw`
import {mountParentActionInbox} from '/school-parent-action-inbox.mjs';
const id=n=>('00000000-0000-4000-8000-'+String(n).padStart(12,'0'));
const school=id(10),guardian=id(11);
let available=true, current=true;
const root=document.querySelector('#screen');
const options={
 current:()=>current,school,guardian,now:Date.parse('2026-12-19T12:00Z'),
 loadChildren:async()=>[{id:id(1),display_name:'Alex'},{id:id(2),display_name:'<Bella> '+ 'LongLinkedChild'.repeat(3)}],
 loadFees:async id_=>{
   if(!available)throw Error('Fixture fee outage');
   return {totals:[{currency:'GBP',minor_digits:2,outstanding_minor:id_===id(1)?'12050':'0'}],bills:[]};
 },
 loadMeetings:async()=>[{id:id(8),school_id:school,guardian_user_id:guardian,student_id:id(2),starts_at:'2026-12-20T13:00Z',status:'confirmed'}],
 go:view=>{document.body.dataset.destination=view;current=false;}
};
document.querySelector('#nav').addEventListener('click',()=>mountParentActionInbox(root,options));
document.querySelector('#fail-fees').addEventListener('click',()=>{available=false;});
`;
test('phone inbox renders both children, keeps appointments during a fee outage, and opens existing panel',async()=>{
 const {chromium}=await import(browser);
 const instance=await chromium.launch({
  ...(process.env.CHROMIUM_BIN?{executablePath:process.env.CHROMIUM_BIN}:{}),args:['--no-sandbox']
 });
 try{
  for(const width of [320,390,1280]){
   const page=await instance.newPage({viewport:{width,height:760},isMobile:width!==1280,hasTouch:width!==1280});
   await page.route('https://school.test/**',async route=>{
    const path=new URL(route.request().url()).pathname;
    if(path==='/inbox')return route.fulfill({contentType:'text/html',body:'<!doctype html><meta name="viewport" content="width=device-width,initial-scale=1"><link rel="stylesheet" href="/workspace.css"><button id="nav">Action inbox</button><button id="fail-fees">Simulate fee outage</button><main class="main"><section id="screen"></section></main><script type="module" src="/fixture.mjs"></script>'});
    if(path==='/fixture.mjs')return route.fulfill({contentType:'text/javascript',body:fixture});
    if(!/^\/[a-z0-9-]+\.(css|mjs)$/.test(path))return route.abort();
    return route.fulfill({contentType:path.endsWith('.css')?'text/css':'text/javascript',body:await fs.readFile(new URL(path.slice(1),root))});
   });
   await page.goto('https://school.test/inbox');
   await page.getByRole('button',{name:'Action inbox'}).click();
   await page.getByRole('heading',{name:'Alex',exact:true}).waitFor();
   await page.getByRole('heading',{name:/^<Bella>/}).waitFor();
   assert.equal(await page.evaluate(()=>document.documentElement.scrollWidth),width);
   assert.ok((await page.getByRole('button',{name:'Review fees'}).boundingBox()).height>=44);
   await page.getByRole('button',{name:'Simulate fee outage'}).click();
   await page.getByRole('button',{name:'Refresh inbox'}).click();
   await page.getByText('Some outstanding fees could not be checked. Refresh the inbox to try again.').waitFor();
   assert.equal(await page.getByRole('heading',{name:'Alex',exact:true}).count(),0);
   await page.getByRole('heading',{name:/^<Bella>/}).waitFor();
   await page.getByRole('button',{name:'Open appointments'}).click();
   assert.equal(await page.locator('body').getAttribute('data-destination'),'Family services');
   await page.close();
  }
 }finally{await instance.close();}
});
