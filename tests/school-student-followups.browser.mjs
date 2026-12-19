import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { test } from 'node:test';
const {chromium}=await import(process.env.PLAYWRIGHT_MODULE||'playwright');
const fixture=`
import {mountStudentFollowups} from './school-student-followups.mjs';
const cls='10000000-0000-0000-0000-000000000001';
const pupil='10000000-0000-0000-0000-000000000002';
const teacher='10000000-0000-0000-0000-000000000003';
const key='10000000-0000-0000-0000-000000000004';
let outcome=null, assigned=false;
window.ops=[];
await mountStudentFollowups(document.querySelector('main'),{
 current:()=>true,
 listClasses:async()=>({classes:[{id:cls,name:'Synthetic 8',academic_year:'2026'}]}),
 load:async(id,offset)=>{window.ops.push(['read',id,offset]);return {
  rows:[{student_id:pupil,student_name:'Synthetic <img src=x onerror=alert(1)> student',absent_days:2,
   latest_absence:'2026-12-17',missing_online_homework:1,assignable_user_ids:[teacher],can_assign:!assigned,followup:assigned?
   {id:key,assignee:'Synthetic Teacher',status:outcome?'resolved':'open',kind:'mixed',outcome}:null}],
  assignees:[{user_id:teacher,name:'Synthetic Teacher'},{user_id:'10000000-0000-0000-0000-000000000005',name:'Others do not teach the subject'}],has_more:false};},
 assign:async(...args)=>{window.ops.push(['assign',...args]);assigned=true;},
 resolve:async(id,note)=>{window.ops.push(['resolve',id,note]);outcome=note;},
 errorText:()=> 'Not available'
});
`;
test('phone and desktop can assign and close a private attendance follow-up',async()=>{
 const browser=await chromium.launch({...(process.env.CHROMIUM_BIN?{executablePath:process.env.CHROMIUM_BIN}:{}),args:['--no-sandbox']});
 try{
  for(const width of [320,1280]){
   const page=await browser.newPage({viewport:{width,height:740},isMobile:width===320,hasTouch:width===320});
   await page.route('https://school.test/**',async route=>{
    const path=new URL(route.request().url()).pathname;
    if(path==='/')return route.fulfill({contentType:'text/html',body:'<!doctype html><meta name="viewport" content="width=device-width,initial-scale=1"><link rel="stylesheet" href="/workspace.css"><link rel="stylesheet" href="/school-mobile-workspace.css"><main class="main" id="screen"></main><script src="/fixture.mjs" type="module"></script>'});
    if(path==='/fixture.mjs')return route.fulfill({contentType:'text/javascript',body:fixture});
    if(['/workspace.css','/school-mobile-workspace.css','/school-student-followups.mjs'].includes(path))return route.fulfill({contentType:path.endsWith('.css')?'text/css':'text/javascript',body:await readFile(new URL('..'+path,import.meta.url))});
    return route.abort();
   });
   await page.goto('https://school.test/');
   await page.getByText('2 absent dates', {exact:false}).waitFor();
   await page.getByText('No online submission recorded for 1 overdue assignment', {exact:false}).waitFor();
   assert.equal(await page.getByRole('option',{name:'Others do not teach the subject'}).count(),0);
   assert.equal(await page.locator('img').count(),0);
   assert.equal(await page.evaluate(()=>document.documentElement.scrollWidth),width);
   await page.getByRole('combobox',{name:'Assign to'}).selectOption({label:'Synthetic Teacher'});
   await page.getByRole('button',{name:'Assign follow-up'}).click();
   await page.getByRole('textbox',{name:'Private staff outcome'}).fill('  Discussed attendance <b> in school.  ');
   await page.getByRole('button',{name:'Save and close follow-up'}).click();
   await page.getByText('Outcome saved.').waitFor();
   assert.match(await page.getByText('Discussed attendance',{exact:false}).innerText(),/<b>/);
   assert.equal(await page.locator('main b').count(),0);
   assert.deepEqual(await page.evaluate(()=>window.ops.map(a=>a[0])),['read','assign','read','resolve','read']);
   assert.equal(await page.evaluate(()=>window.ops[3][2]),'Discussed attendance <b> in school.');
   await page.close();
  }
 }finally{await browser.close();}
});
