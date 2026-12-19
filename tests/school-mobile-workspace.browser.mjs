import assert from 'node:assert/strict';
import fs from 'node:fs/promises';
import {test} from 'node:test';

const env=process.env.PLAYWRIGHT_MODULE;
const instantiate=async()=> (env?await import(env):await import('playwright')).chromium.launch({
 ...(process.env.CHROMIUM_BIN?{executablePath:process.env.CHROMIUM_BIN}:{}),args:['--no-sandbox']
});
const root=new URL('../',import.meta.url);
const fixture=String.raw`
const child='10000000-0000-0000-0000-000000000001';
const roles={
 student: async(screen)=> (await import('/school-student-overview.mjs')).mountStudentOverview(screen,{
 current:()=>true,loadToday:async()=>({periods:[]}),loadExams:async()=>[],loadLearning:async()=>[],
 loadResults:async()=>[],loadAttendance:async()=>({}),go:()=>{}
 }),
 parent: async(screen)=> (await import('/school-parent-overview.mjs')).mountParentOverview(screen,{
 current:()=>true,loadRoster:async()=>({roster:[
 {student_id:'one',display_name:'SyntheticChild'.repeat(9),status:'present'},{student_id:'two',display_name:'Second synthetic child',status:'late'}]}),
 loadResults:async()=>[{title:'Synthetic academic assessment',score:75,max_marks:100}],go:()=>{}
 }),
 teacher: async(screen)=> (await import('/school-teacher-overview.mjs')).mountTeacherOverview(screen,{
 schoolId:'synthetic',branchId:'branch',branchName:'SyntheticBranch'.repeat(10),
 rpc:async(name)=>name==='schools_attendance_lessons'?[]:{
 classes:[{id:'class',name:'SyntheticClass'.repeat(12),branch_name:'Synthetic branch',subjects:[]}],
 summary:{total:12,present:9,late:1,absent:2,excused:0}
 },panels:['Classes','Attendance','Timetable'],navigate:()=>{}
 }),
 'parent-attendance':async(screen)=>{
 const {mountGuardianAttendanceCalendar}=await import('/school-guardian-attendance.mjs');
 await mountGuardianAttendanceCalendar(screen,{call:async(method,args)=>method.endsWith('children')?[{id:child,display_name:'Synthetic child'}]:
 method.endsWith('summary')?{period:'month',today:'2026-12-19',start_date:'2026-12-01',days:[{date:'2026-12-19',lesson_counts:{present:1}}]}:
 {date:args.p_day,lessons:[{subject:'Synthetic mathematics',begins_at:'2026-12-19T10:00:00Z',ends_at:'2026-12-19T11:00:00Z',status:'present'}]}});
 },
 'parent-leave':async(screen)=>{
 const {mountGuardianLeave}=await import('/school-guardian-leave.mjs');
 await mountGuardianLeave(screen,{call:async(method)=>method.endsWith('children')?[{id:child,display_name:'Synthetic child'}]:
 {today:'2026-12-19',time_zone:'UTC',requests:[]}});
 },
 'parent-fees':async(screen)=>{
 const {mountParentFees}=await import('/school-parent-fees.mjs');
 await mountParentFees(screen,{active:()=>true,read:async(id)=>!id?{children:[{student_id:child,display_name:'Synthetic child'}]}:
 {bills:[{label:'SyntheticStatement'.repeat(12),billing_month:'2026-12-01',due_date:'2026-12-28',currency:'PKR',minor_digits:2,
 amount_minor:450000,paid_minor:150000,outstanding_minor:300000}],totals:[],has_more:false}});
 },
 owner: async(screen)=> {
 const {renderSchoolAdminOverview}=await import('/school-admin-overview.mjs');
 screen.innerHTML=renderSchoolAdminOverview({scope:'all',week:[],absent:[],upcoming:[],branches:[],totals:{},admissions:{},today:{present:8,absent:2},time_zone:'UTC'});
 screen.insertAdjacentHTML('beforeend','<section class="card overview-panel"><h2>Attendance register</h2><div class="row"><button type="button" class="quiet">Choose branch</button><label>Assessment date<input type="date" value="2026-12-19"></label></div><div class="scroll" data-wide-table tabindex="0" aria-label="Attendance register"><table class="table"><thead><tr><th>Student</th><th>Class</th><th>Subject</th><th>Status</th><th>Actions</th></tr></thead><tbody><tr><td>Synthetic student</td><td>Grade 8</td><td>Mathematics</td><td>Absent</td><td><button type="button" class="quiet">View complete attendance record</button></td></tr></tbody></table></div></section>');
 }
};
const role=new URL(location.href).searchParams.get('role');
const screen=document.querySelector('#screen');
for(const id of ['sidebar','screen','choose-school','choose-branch','my-profile','signout','open-nav'])document.getElementById(id).hidden=false;
document.querySelector('#session-opening').hidden=true;
document.querySelector('#nav').innerHTML='<button class="nav" type="button">Overview</button>';
const mobileMenu=(open)=>{
 const opener=document.querySelector('#open-nav');
 document.querySelector('#sidebar').classList.toggle('open',open);
 opener.setAttribute('aria-expanded',String(open));
 if(!open)opener.focus({preventScroll:true});
};
document.querySelector('#open-nav').onclick=()=>mobileMenu(true);
document.querySelector('#close-nav').onclick=()=>mobileMenu(false);
document.querySelector('#screen').onclick=()=>document.documentElement.dataset.screenTapped='yes';
await import('/pwa.js');
document.querySelector('#choose-branch').addEventListener('click',()=>document.querySelector('#branch-picker').showModal());
await import('/school-mobile-header.mjs');
await roles[role](screen);
document.documentElement.dataset.fixtureReady='yes';
`;
const app=(await fs.readFile(new URL('app.html',root),'utf8')).replace(/<script\b[^>]*>[\s\S]*?<\/script>/g,'')
 .replace('</head>','<script type="module" src="/fixture.mjs"></script></head>');
const stylesheet='<link rel="stylesheet" href="/school-mobile-workspace.css">';
const view=(breakpoint)=> breakpoint===1280?'desktop':'phone';
test('workspace roles stay within device width; table scroll and mobile targets remain usable',async()=>{
 const chromium=await instantiate();
 try{
  for(const width of [320,390,720,1280]) for(const role of ['student','parent','teacher','owner','parent-attendance','parent-leave','parent-fees']){
   const page=await chromium.newPage({viewport:{width,height:800},isMobile:width!==1280,hasTouch:width!==1280,...(width!==1280?{userAgent:'Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X)'}:{})});
   await page.route('https://school.test/**',async(route)=>{
    const path=new URL(route.request().url()).pathname;
    if(path==='/app.html')return route.fulfill({body:process.env.BASELINE?app:app.replace('</head>',stylesheet+'</head>'),contentType:'text/html'});
    if(path==='/fixture.mjs')return route.fulfill({body:fixture,contentType:'text/javascript'});
    if(!/^\/[a-z0-9-]+\.(css|mjs|js)$/.test(path))return route.abort();
    try{await route.fulfill({body:await fs.readFile(new URL(path.slice(1),root)),contentType:path.endsWith('.css')?'text/css':'text/javascript'});}
    catch{return route.fulfill({status:404,body:'Not found'});}
   });
   await page.goto('https://school.test/app.html?role='+role);
   await page.waitForSelector('html[data-fixture-ready="yes"]');
   assert.ok((await page.locator('#screen').innerText()).length>40,role);
   const limits=await page.evaluate(()=>({page:document.documentElement.scrollWidth,viewport:innerWidth,
    table:document.querySelector('[data-wide-table]')?.clientWidth,contents:document.querySelector('[data-wide-table]')?.scrollWidth,
    schoolTarget:document.querySelector('#choose-school').getBoundingClientRect().height}));
   assert.equal(limits.viewport,width,`${role} ${view(width)} viewport`);
   assert.equal(limits.page,width,`${role} ${width} must not page-scroll`);
   if(width!==1280){
    const toolbar=await page.locator('.content > .top').evaluate(node=>[...node.querySelectorAll('button')].filter(el=>el.getClientRects().length).map(el=>el.id));
    assert.deepEqual(toolbar,['open-nav','my-profile'],`${role} ${width} top bar controls`);
    assert.ok((await page.locator('.content > .top').boundingBox()).height<=66);
    assert.ok((await page.locator('#my-profile').boundingBox()).width>=44);
    await page.locator('#open-nav').click();
    assert.ok((await page.locator('#nav .nav').boundingBox()).height>=44,`${role} ${width} navigation tap target`);
    await page.getByText('School & account', {exact:true}).click();
    for(const id of ['choose-school','choose-branch','signout']) {
      assert.ok((await page.locator('#sidebar #'+id).boundingBox()).height>=44);
      assert.equal(await page.locator('#'+id).count(),1);
    }
    if(role==='owner'){
      const edge=await page.locator('#sidebar').boundingBox();
      await page.touchscreen.tap((edge.width+width)/2,190);
      assert.equal(await page.locator('#open-nav').getAttribute('aria-expanded'),'false','Outside tap closes the drawer');
      assert.equal(await page.locator('html').getAttribute('data-screen-tapped'),null,'Outside tap does not activate the page behind');
      assert.equal(await page.locator('#open-nav').evaluate(b=>document.activeElement===b),true);
      await page.locator('#screen').evaluate(s=>{const spacer=document.createElement('div');spacer.style.height='1600px';s.append(spacer);window.scrollTo(0,window.innerHeight);});
      await page.locator('#open-nav').click();
      if(!await page.locator('#mobile-workspace-controls').evaluate(d=>d.open))await page.getByText('School & account',{exact:true}).click();
      await page.locator('#schools-install').tap();
      assert.equal(await page.locator('#open-nav').getAttribute('aria-expanded'),'false','Install dismisses the drawer');
      await page.getByText(/On iPhone or iPad: open this page in Safari/).waitFor();
      await page.waitForFunction(()=>{const r=document.querySelector('#schools-install-hint').getBoundingClientRect();return r.top>=60&&r.bottom<=innerHeight;});
      await page.locator('#open-nav').click();
      if(!await page.locator('#mobile-workspace-controls').evaluate(d=>d.open))await page.getByText('School & account',{exact:true}).click();
      await page.locator('#my-profile').evaluate(b=>b.hidden=true);
      await page.locator('#mobile-account').evaluate(b=>b.hidden=false);
      assert.ok((await page.locator('#mobile-account').boundingBox()).width>=44);
      await page.locator('#mobile-account').evaluate(b=>b.hidden=true);
      await page.locator('#my-profile').evaluate(b=>b.hidden=false);
      await page.locator('#sidebar #choose-branch').click();
      assert.equal(await page.locator('#branch-picker').evaluate(dialog=>dialog.open),true);
      await page.keyboard.press('Escape');
      assert.equal(await page.locator('#branch-picker').evaluate(dialog=>dialog.open),false);
      await page.setViewportSize({width:1280,height:800});
      await page.waitForSelector('.top #choose-school');
      await page.setViewportSize({width,height:800});
      await page.waitForFunction(()=>document.querySelector('#sidebar #choose-school'));
      await page.locator('#open-nav').evaluate(button=>button.hidden=true);
      await page.waitForFunction(()=>document.querySelector('.top #schools-install'));
      await page.locator('#open-nav').evaluate(button=>button.hidden=false);
      await page.waitForFunction(()=>document.querySelector('#sidebar #choose-school'));
    }
    if(role==='owner'&&width<=390)assert.ok(limits.contents>limits.table,'Wide data stays in a separately scrollable table');
   }
   if(width===1280){assert.ok(limits.schoolTarget>0);assert.equal(await page.locator('.top #signout').count(),1);}
   if(role==='parent-attendance'){
    if(width!==1280)await page.locator('#sidebar').evaluate(side=>side.classList.remove('open'));
    await page.getByRole('list',{name:'December 2026 attendance'}).locator('button:enabled').last().click();
    const attendance=page.getByRole('dialog',{name:'Lesson attendance details'});
    await attendance.getByText('Synthetic mathematics').waitFor();
    assert.ok((await attendance.boundingBox()).width<width);
    await page.keyboard.press('Escape');
    assert.equal(await attendance.count(),0);
   }
   if(role==='parent-leave')assert.equal(await page.locator('#screen input[type=date]').count(),2);
   if(role==='parent-fees')assert.match(await page.locator('.student-fees-bill').innerText(),/Part-paid/);
   await page.close();
  }
 }finally{await chromium.close();}
});
