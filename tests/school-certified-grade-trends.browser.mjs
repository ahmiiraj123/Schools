import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import {test} from 'node:test';
const {chromium}=await import(process.env.PLAYWRIGHT_MODULE||'playwright');
const fixture=`
import {mountCertifiedGradeTrends} from './school-certified-grade-trends.mjs';
const key=n=>'70000000-0000-0000-0000-'+String(n).padStart(12,'0');
const cls=key(1),subject=key(2),id=key(9);
const teacher=location.search.includes('teacher'), eligible=[3,4,5].map(n=>({id:key(n),name:'Published '+n,school_date:'2026-12-1'+n}));
let series=teacher?[{id,title:'Existing series',rubric_version:'R-v1',subject:'Maths'}]:[];
window.calls=[];
await mountCertifiedGradeTrends(document.querySelector('main'),{
 current:()=>true,
 workspace:async(c,s)=>!c?{classes:[{id:cls,name:'Class fixture'}],can_certify:!teacher}:
  {subjects:[{id:subject,name:'Maths'}],can_certify:!teacher,series,papers:s?eligible:[]},
 preview:async(r)=>{window.calls.push(['preview',r]);return {state:'ready',title:series[0].title,rubric_version:series[0].rubric_version,
  complete_students:2,rows:[{student_name:'Synthetic <img src=x> learner',scores:[80,75,65],drop_points:15}],papers:eligible};},
 certify:async(...a)=>{window.calls.push(['certify',...a]);series=[{id,title:a[2],rubric_version:a[3],subject:'Maths'}];return {id};},
 disable:async(r)=>{window.calls.push(['disable',r]);series=[]},
 errorText:()=> 'Unavailable'
});
`;
test('staff certification and exact grade preview at phone and desktop widths',async()=>{
 const browser=await chromium.launch({...(process.env.CHROMIUM_BIN?{executablePath:process.env.CHROMIUM_BIN}:{}),args:['--no-sandbox']});
 try{
  for(const [width,teacher] of [[320,false],[1280,true]]){
   const page=await browser.newPage({viewport:{width,height:760},isMobile:width===320,hasTouch:width===320});
   await page.route('https://school.test/**',async route=>{
    const path=new URL(route.request().url()).pathname;
    if(path==='/')return route.fulfill({contentType:'text/html',body:'<!doctype html><meta name="viewport" content="width=device-width,initial-scale=1"><link rel="stylesheet" href="/workspace.css"><link rel="stylesheet" href="/school-mobile-workspace.css"><main class="main" id="screen"></main><script src="/fixture.mjs" type="module"></script>'});
    if(path==='/fixture.mjs')return route.fulfill({contentType:'text/javascript',body:fixture});
    if(['/workspace.css','/school-mobile-workspace.css','/school-certified-grade-trends.mjs'].includes(path))return route.fulfill({contentType:path.endsWith('.css')?'text/css':'text/javascript',body:await readFile(new URL('..'+path,import.meta.url))});
    return route.abort();
   });
   await page.goto('https://school.test/?'+(teacher?'teacher':'manager'));
   if(teacher){
    await page.getByRole('button',{name:'Preview matching pupils'}).click();
    assert.equal(await page.getByText('Certify a comparable series').count(),0);
    assert.equal(await page.getByRole('button',{name:'Disable series'}).count(),0);
   }else{
    await page.getByLabel('Subject').selectOption({label:'Maths'});
    await page.getByLabel('Series name').fill('Autumn portfolio');
    await page.getByLabel('Shared rubric version').fill('R-v1');
    for(const n of [3,4,5])await page.getByLabel('Published '+n,{exact:false}).check();
    await page.getByRole('button',{name:'Certify series'}).click();
    assert.deepEqual(await page.evaluate(()=>window.calls),[],'no write without certification');
    await page.getByLabel('I confirm these papers',{exact:false}).check();
    await page.getByRole('button',{name:'Certify series'}).click();
   }
   await page.getByText('15 percentage points lower',{exact:false}).waitFor();
   for(const mark of ['80%','75%','65%'])assert.equal(await page.getByText(mark,{exact:true}).count(),1);
   assert.equal(await page.locator('img').count(),0,'names are escaped');
   assert.equal(await page.evaluate(()=>document.documentElement.scrollWidth),width);
   if(!teacher){
    await page.getByRole('button',{name:'Disable series',exact:true}).click();
    assert.ok(!(await page.evaluate(()=>window.calls)).some(x=>x[0]==='disable'));
    await page.getByRole('button',{name:'Confirm disable'}).click();
    await page.getByText('Series disabled.',{exact:false}).waitFor();
    assert.deepEqual(await page.evaluate(()=>window.calls.map(a=>a[0])),['certify','preview','disable']);
   }
   await page.close();
  }
 }finally{await browser.close();}
});
