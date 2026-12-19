import assert from 'node:assert/strict';
import fs from 'node:fs/promises';
const {chromium}=await import(process.env.PLAYWRIGHT_MODULE||'playwright');
const browser=await chromium.launch(process.env.CHROMIUM_BIN?{executablePath:process.env.CHROMIUM_BIN,args:['--no-sandbox']}:{});
try {
 const page=await browser.newPage({viewport:{width:330,height:760},isMobile:true,hasTouch:true});
 await page.route('https://fixture.invalid/**',async route=>{
  const path=new URL(route.request().url()).pathname.slice(1);
  const body=path==='app'?'<meta name="viewport" content="width=device-width,initial-scale=1"><link rel="stylesheet" href="/workspace.css"><main id="root"></main>':
   await fs.readFile(new URL('../'+path,import.meta.url),'utf8');
  await route.fulfill({body,contentType:path==='app'?'text/html':path.endsWith('.css')?'text/css':'text/javascript'});
 });
 await page.goto('https://fixture.invalid/app');
 await page.evaluate(async()=>{
  const {mountPeriodCover}=await import('/school-period-cover.mjs');
  const root=document.querySelector('#root'), state={assignments:[],loads:0,stale:false};
  window.fixtureState=state;
  const base={branch_name:'Synthetic branch',class_name:'Synthetic class',subject_name:'Mathematics',begins_at:'2026-12-19T12:00:00Z',ends_at:'2026-12-19T12:30:00Z',room:'Room 2',teacher_user_id:'regular',teacher_name:'Regular teacher',original_teacher_name:'Regular teacher',needs_cover:true,approved_leave:true,eligible_teacher_ids:['free']};
  const data=()=>({time_zone:'UTC',teachers:[
   {user_id:'free',display_name:'Available teacher',membership_active:true},
   {user_id:'busy',display_name:'Already teaching',membership_active:true},
   {user_id:'off',display_name:'Away',membership_active:true},
  ],periods:[{...base,id:'math',...(state.assignments.length?{teacher_user_id:'free',teacher_name:'Available teacher',needs_cover:false,covering:true,eligible_teacher_ids:[]}:null)},{...base,id:'locked',subject_name:'English',locked:true,eligible_teacher_ids:[]},{...base,id:'today',subject_name:'Science',needs_cover:false,approved_leave:false,eligible_teacher_ids:['busy']}]});
  await mountPeriodCover(root,{current:()=>!state.stale,errorText:()=> 'Could not save',call:async(route,args)=>{
   if(route==='schools_period_cover_options'){state.loads++;return data();}
   if(route==='schools_save_period_teacher'){state.assignments.push(args);return args.p_lesson_id;}
   throw Error('Unexpected route');
  }});
 });
 assert.ok(await page.getByText('Needs cover (2)',{exact:true}).isVisible());
 const maths=page.locator('article').filter({hasText:'Mathematics'});
 assert.ok(await maths.isVisible());
 assert.deepEqual(await maths.locator('select option').allTextContents(),['Choose an available teacher','Available teacher']);
 assert.equal(await page.locator('article').filter({hasText:'English'}).locator('select').count(),0);
 await maths.locator('select').selectOption('free');
 await maths.getByRole('button',{name:'Assign substitute'}).click();
 await page.getByText('Needs cover (1)',{exact:true}).waitFor();
 assert.deepEqual(await page.evaluate(()=>window.fixtureState.assignments),[{p_lesson_id:'math',p_teacher:'free',p_expected_teacher:'regular'}]);
 assert.equal(await page.evaluate(()=>window.fixtureState.loads),2);
 await page.getByText('Cover assigned (1)',{exact:true}).click();
 assert.ok(await page.getByText('Assigned cover: Available teacher',{exact:true}).isVisible());
 assert.equal(await page.evaluate(()=>document.documentElement.scrollWidth),330,'Narrow mobile layout must not overflow');
 console.log('Substitute cover manager browser: prioritized queue, safe options, locked row, refresh and assignment confirmation passed.');
} finally {await browser.close();}
