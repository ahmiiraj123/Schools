import {strict as a} from 'node:assert';
import {readFileSync} from 'node:fs';
import {launchEligible,admissionReady,closedNotice,admissionPayload,careerPayload,validChallenge} from '../dawn-science-school.mjs';
const config={url:'https://rjtqpzdybheyvbobelml.supabase.co',key:'sb_publishable_fixture'};
a.equal(launchEligible('https://schools-workspace-live.pages.dev',config),true);
a.equal(launchEligible('https://dev.pages.dev',config),false);
a.equal(launchEligible('https://schools-workspace-live.pages.dev',{...config,url:'https://another.example'}),false);
a.equal(admissionReady({enabled:false}),false);
a.equal(admissionReady({enabled:true,open:true,siteKey:'valid_sitekey_test',branches:[{id:'invalid',name:'Barnala'}]}),false);
a.equal(admissionReady({enabled:true,open:true,siteKey:'valid_sitekey_test',branches:[{id:'12345678-1234-1234-1234-123456789012',name:'Barnala'}]}),true);
const fields=new FormData();for(const [k,v] of Object.entries({branch:'branch',grade:'Grade 4',name:' Adult ',email:'test@example.test',adult:'yes',student:'not sent'}))fields.set(k,v);
a.deepEqual(admissionPayload(fields,'token'),{action:'apply',branchId:'branch',intendedGrade:'Grade 4',contactName:'Adult',contactEmail:'test@example.test',adultContact:true,captchaToken:'token',website:''});
a.deepEqual(careerPayload(fields,'vacancy','token'),{action:'apply',school_slug:'dsc',vacancy_id:'vacancy',name:'Adult',email:'test@example.test',message:'',challenge_token:'token'});
a.equal(validChallenge(''),false);
const future = new Date('2026-12-17T00:00:00Z');
a.match(closedNotice('2027-04-01',future),/1 April 2027/);
a.match(closedNotice(null,future),/check back for the next intake/);
a.match(closedNotice('2027-02-31',future),/check back for the next intake/);
a.equal(admissionReady({enabled:true,open:false,siteKey:'valid_sitekey_test',branches:[{id:'12345678-1234-1234-1234-123456789012',name:'Barnala'}]}),false);
const routes=['','-about','-branches','-admissions','-jobs','-contact'];
for(const route of routes){
 const page=readFileSync(new URL('../dawn-science-school'+route+'.html',import.meta.url),'utf8');
 a.equal((page.match(/aria-current="page"/g)||[]).length,2);
 for(const link of routes)a.ok(page.includes('href="./dawn-science-school'+link+'.html"'));
 a.match(page,/href="\.\/app\.html"/);
 a.doesNotMatch(page,/href="(?:tel:|mailto:)/);
 a.equal(page.includes('type="module" src="./dawn-science-school.mjs?'),route==='-admissions'||route==='-jobs');
}
const siteFiles=routes.map(route=>readFileSync(new URL('../dawn-science-school'+route+'.html',import.meta.url),'utf8'));
for(const page of siteFiles){
 a.match(page,/<head>[\s\S]*<title>/);
 a.match(page,/\.\/dawn-science-school\.css\?v=static-insights-1/);
 a.equal((page.match(/<h1>/g)||[]).length,1);
 a.match(page,/class="skip" href="#main"/);
 a.match(page,/<main id="main">/);
 a.match(page,/<details class="mobile-nav">/);
 a.match(page,/<footer class="site-footer">/);
 a.doesNotMatch(page,/<iframe|navigator\.geolocation|<img[^>]*https?:/i);
}
a.match(siteFiles[0],/Illustration · science and discovery/);
a.match(siteFiles[0],/class="sunrise-scene"/);
a.match(siteFiles[2],/id="barnala"/);
a.match(siteFiles[2],/id="bhimber"/);
a.match(siteFiles[2],/Exact map pins are not listed/);
for(const locality of ['Barnala','Bhimber']){
 a.ok(siteFiles[2].includes('query='+locality+'%2C%20Azad%20Jammu%20and%20Kashmir'));
 a.ok(siteFiles[2].includes('View '+locality+' area map'));
}
a.doesNotMatch(siteFiles[2],/maps\/dir|destination=|api=1&amp;query=Dawn/);
a.match(siteFiles[3],/id="admissions-status" role="status"/);
a.match(siteFiles[3],/id="admissions-form"/);
a.match(siteFiles[4],/id="jobs-status" role="status"/);
a.match(siteFiles[4],/id="jobs-list"/);
const visualCss=readFileSync(new URL('../dawn-science-school.css',import.meta.url),'utf8');
a.match(visualCss,/@media\s*\(prefers-reduced-motion:\s*reduce\)/);
a.match(visualCss,/:focus-visible/);
