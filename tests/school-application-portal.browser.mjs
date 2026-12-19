import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import {test} from 'node:test';

test('staged portal entry through email verification, saved steps, private statuses and link reuse',async()=>{
 const {chromium}=await import(process.env.PLAYWRIGHT_MODULE||'playwright');
 const browser=await chromium.launch({args:['--no-sandbox'],...(process.env.CHROMIUM_BIN?{executablePath:process.env.CHROMIUM_BIN}:{})});
 const app='https://stage.example.test/application-status.html',origin=new URL(app).origin;
 const edge='https://synthetic.supabase.co',target='aaaaaaaa-0000-4000-8000-000000000001';
 const confirmation='bbbbbbbb-0000-4000-8000-000000000002';
 try{
  for(const kind of ['admission','job']){
   const page=await browser.newPage({viewport:{width:390,height:844},isMobile:true,hasTouch:true});
   page.setDefaultTimeout(8000);
   const code=(kind==='admission'?'a':'b').repeat(64);
   const session='c'.repeat(64),ref=(kind==='admission'?'ADM':'JOB')+'-1234567ABCDEF012';
   const contactType=kind==='admission'?'guardian':'self';
   const emails=[],requests=[];let submitted=false, consumed=false, draft={};
   await page.route(origin+'/**',async route=>{
    const name=new URL(route.request().url()).pathname.slice(1);
    if(name==='application-portal-config.js')return route.fulfill({contentType:'application/javascript',
     body:'window.SCHOOLS_APPLICATION_PILOT='+JSON.stringify({url:edge,key:'sb_publishable_fixture',applicationPortalSiteKey:'fixture-site'})+';'});
    if(!/^(?:application-status\.html|school-(?:application-portal|verified-admissions|job-verified-details)\.(?:mjs|css))$/.test(name))return route.abort();
    const mime=name.endsWith('.html')?'text/html':name.endsWith('.css')?'text/css':'application/javascript';
    return route.fulfill({contentType:mime,body:await readFile(new URL('../'+name,import.meta.url),'utf8')});
   });
   await page.route('https://challenges.cloudflare.com/**',route=>route.fulfill({contentType:'application/javascript',
    body:"window.turnstile={render(node,o){o.callback('fixture-challenge');return 1},reset(){},remove(){}};"}));
   await page.route(edge+'/**',async route=>{
    const headers={'access-control-allow-origin':origin,'access-control-allow-headers':'apikey,content-type','access-control-allow-methods':'POST,OPTIONS'};
    const send=(body,status=200)=>route.fulfill({status,headers,json:body});
    if(route.request().method()==='OPTIONS')return route.fulfill({status:204,headers});
    const p=route.request().postDataJSON();requests.push(p);
    if(p.action==='options')return send({targets:[{id:target,label:kind==='admission'?'Synthetic campus':'Synthetic vacancy'}]});
    if(p.action==='begin'){
     assert.equal(p.contactType,contactType);assert.equal(p.target,target);assert.equal(p.challenge,'fixture-challenge');
     emails.push({to:p.email,link:app+'#access='+code});return send({accepted:true},202);
    }
    if(p.action==='exchange'){
     if(p.token!==code||consumed)return send({error:'invalid_or_expired'},401);
     consumed=true;return send({session});
    }
    assert.equal(p.session,session);
    const stage=kind==='admission'?'submitted':'received';
    if(p.action==='intake')return send({kind,target,contactType,email:emails[0].to,applicationNumber:submitted?ref:null});
    if(p.action==='admission-draft'){draft={...draft,...p.input,...(p.step===3?{education_complete:true}:{})};return send({draft,completed:false});}
    if(p.action===kind+'-submit'){
     if(kind==='admission')assert.equal(p.input.confirmed,true);
     else{assert.equal(p.input.vacancy_id,target);assert.ok(p.input.pdf_base64);}
     submitted=true;return send({kind,applicationNumber:ref,receiptQueued:true,application_id:confirmation,status:'submitted',stage});
    }
    if(p.action==='status')return send({kind,applicationNumber:ref,stage:'interview'});
    throw Error('Unexpected request '+p.action);
   });
   await page.goto(app);
   await page.getByRole('button',{name:kind==='admission'?'Start admission':'Start job application'}).click();
   if(kind==='admission'){
    await page.getByRole('combobox',{name:'Branch',exact:true}).selectOption(target);
    await page.getByRole('combobox',{name:'Who is applying?'}).selectOption('guardian');
   }else await page.getByRole('combobox',{name:'Vacancy',exact:true}).selectOption(target);
   await page.getByLabel(kind==='admission'?'Parent, guardian or adult applicant email':'Applicant email').fill('verified@example.invalid');
   await page.getByRole('button',{name:'Email my verification link'}).click();
   await page.getByText(/a verification link will arrive/).waitFor();
   assert.equal(emails.length,1);
   assert.equal(requests.some(p=>p.action==='admission-draft'||p.action==='job-submit'),false);
   await page.goto('about:blank');await page.goto(emails[0].link);await page.getByRole('button',{name:'Open my application'}).click();
   if(kind==='admission'){
    await page.getByLabel('Contact name').fill('Synthetic Guardian');
    assert.equal(await page.getByRole('combobox',{name:'Who is applying?'}).inputValue(),'guardian');
    await page.getByLabel(/I am the applicant and aged 18/).check();
    await page.getByText('Save and continue',{exact:true}).click();
    await page.getByLabel('Student full name').fill('Synthetic Student');
    await page.getByRole('combobox',{name:'Preferred branch'}).selectOption(target);
    await page.getByLabel('Year or grade requested').fill('Grade 4');
    await page.getByText('Save and continue',{exact:true}).click();
    await page.getByText('Save and continue',{exact:true}).click();
    await page.reload();
    await page.getByLabel(/I confirm the information is correct/).check();
   }else{
    await page.getByLabel('Full name').fill('Synthetic Person');
    await page.getByLabel(/CV \(optional PDF/).setInputFiles({name:'fixture.pdf',mimeType:'application/pdf',buffer:Buffer.from('%PDF-1.4\nfixture\n%%EOF')});
   }
   await page.getByRole('button',{name:'Submit application'}).click();
   await page.getByText('Application number: '+ref,{exact:true}).waitFor();
   await page.getByRole('button',{name:'Refresh status'}).click();
   await page.getByText('Interview',{exact:true}).waitFor();
   assert.equal(page.url(),app);
   await page.goto('about:blank');await page.goto(emails[0].link);await page.getByRole('button',{name:'Open my application'}).click();
   await page.getByText(/This link has expired or was already used/).waitFor();
   await page.close();
  }
 }finally{await browser.close();}
});
