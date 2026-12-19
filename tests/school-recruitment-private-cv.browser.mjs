import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import {test} from 'node:test';

test('explicit private CV action downloads only the selected record as an attachment',async()=>{
 const {chromium}=await import(process.env.PLAYWRIGHT_MODULE||'playwright');
 const browser=await chromium.launch({args:['--no-sandbox'],...(process.env.CHROMIUM_BIN?{executablePath:process.env.CHROMIUM_BIN}:{})});
 try{
  const fixture='https://recruitment.synthetic.test', bytes='%PDF-1.7\n%%EOF';
  const school='10000000-0000-4000-8000-000000000001';
  const vacancy='20000000-0000-4000-8000-000000000002';
  const applicant='30000000-0000-4000-8000-000000000003';
  const absent='30000000-0000-4000-8000-000000000004';
  const page=await browser.newPage({viewport:{width:390,height:844},acceptDownloads:true});
  page.setDefaultTimeout(8000);
  await page.route(fixture+'/**',async r=>{
   const u=new URL(r.request().url());
   if(u.pathname==='/'){
    const script=[
     "import {mountSchoolRecruitment} from '/school-recruitment.mjs';",
     "import {stagedCvAction} from '/school-hire-staging.mjs';",
     "const requestEnabled=new URL(location.href).searchParams.get('recruiter')==='yes';",
     "const apiOrigin='https://synthetic.supabase.co';",
     "const calls=[];window.fixtureCalls=calls;",
     "const downloadCv=stagedCvAction({origin:location.origin,apiOrigin,school:"+JSON.stringify(school)+",config:{enabled:requestEnabled,origin:location.origin,apiOrigin},current:()=>requestEnabled,call:async p=>{calls.push(p);return {pdf_base64:"+JSON.stringify(Buffer.from(bytes).toString('base64'))+"};}});",
     "await mountSchoolRecruitment(document.querySelector('#fixture'),{downloadCv,call:async action=>{",
     "if(action==='vacancies')return [{id:"+JSON.stringify(vacancy)+",title:'Synthetic Vacancy',role:'teacher',status:'published',application_count:2}];",
     "if(action==='applications')return [{id:"+JSON.stringify(applicant)+",name:'Selected candidate',email:'fixture@example.invalid',status:'received',cv_available:true},",
     "{id:"+JSON.stringify(absent)+",name:'Candidate without a CV',email:'other@example.invalid',status:'received',cv_available:false}];throw Error('Unexpected call');}});"
    ].join('\n');
    return r.fulfill({contentType:'text/html',body:'<!doctype html><meta name="viewport" content="width=device-width"><div id="fixture"></div><script type="module">'+script+'</script>'});
   }
   if(!['/school-recruitment.mjs','/school-hire-staging.mjs'].includes(u.pathname))return r.abort();
   return r.fulfill({contentType:'application/javascript',body:await readFile(new URL('../'+u.pathname.slice(1),import.meta.url))});
  });
  await page.goto(fixture+'/?recruiter=no');
  await page.getByRole('button',{name:'View applications'}).click();
  await page.getByText('Selected candidate',{exact:true}).waitFor();
  assert.equal(await page.getByRole('button',{name:'Download CV (PDF)'}).count(),0);
  assert.deepEqual(await page.evaluate(()=>window.fixtureCalls),[]);
  await page.goto(fixture+'/?recruiter=yes');
  await page.getByRole('button',{name:'View applications'}).click();
  await page.getByText('Candidate without a CV',{exact:true}).waitFor();
  assert.equal(await page.getByRole('button',{name:'Download CV (PDF)'}).count(),1);
  const event=page.waitForEvent('download');
  await page.getByRole('button',{name:'Download CV (PDF)'}).click();
  const file=await event;
  assert.equal(file.suggestedFilename(),'Applicant-CV.pdf');
  assert.equal(await readFile(await file.path(),'utf8'),bytes);
  assert.deepEqual(await page.evaluate(()=>window.fixtureCalls),[{p_school_id:school,p_action:'download_cv',p_input:{id:applicant}}]);
  assert.equal(await page.locator('iframe,embed,object').count(),0);
  assert.equal(page.url(),fixture+'/?recruiter=yes');
 }finally{await browser.close();}
});
