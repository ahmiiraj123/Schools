import {strict as a} from 'node:assert';
import {readFileSync} from 'node:fs';
import {launchEligible,admissionReady,admissionPayload,careerPayload,validChallenge} from '../dawn-science-school.mjs';
const config={url:'https://rjtqpzdybheyvbobelml.supabase.co',key:'sb_publishable_fixture'};
a.equal(launchEligible('https://schools-workspace-live.pages.dev',config),true);
a.equal(launchEligible('https://dev.pages.dev',config),false);
a.equal(launchEligible('https://schools-workspace-live.pages.dev',{...config,url:'https://another.example'}),false);
a.equal(admissionReady({enabled:false}),false);
a.equal(admissionReady({enabled:true,siteKey:'valid_sitekey_test',branches:[{id:'invalid',name:'Barnala'}]}),false);
a.equal(admissionReady({enabled:true,siteKey:'valid_sitekey_test',branches:[{id:'12345678-1234-1234-1234-123456789012',name:'Barnala'}]}),true);
const fields=new FormData();for(const [k,v] of Object.entries({branch:'branch',grade:'Grade 4',name:' Adult ',email:'test@example.test',adult:'yes',student:'not sent'}))fields.set(k,v);
a.deepEqual(admissionPayload(fields,'token'),{action:'apply',branchId:'branch',intendedGrade:'Grade 4',contactName:'Adult',contactEmail:'test@example.test',adultContact:true,captchaToken:'token',website:''});
a.deepEqual(careerPayload(fields,'vacancy','token'),{action:'apply',school_slug:'dsc',vacancy_id:'vacancy',name:'Adult',email:'test@example.test',message:'',challenge_token:'token'});
a.equal(validChallenge(''),false);
const html=readFileSync(new URL('../dawn-science-school.html',import.meta.url),'utf8');
for(const id of ['home','about','academics','admissions','contact','jobs']){a.ok(html.includes('href="#'+id+'"'));a.ok(html.includes('id="'+id+'"'));}
a.match(html,/href="\.\/app\.html"/);
a.doesNotMatch(html,/href="(?:tel:|mailto:)/);
