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
 a.equal(page.includes('type="module"'),route==='-admissions'||route==='-jobs');
}
