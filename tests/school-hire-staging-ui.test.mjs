import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import test from 'node:test';
import {stagedHireAction,stagedCvAction} from '../school-hire-staging.mjs';

const origin='https://verified-hire.synthetic.test',host='https://synthetichire.supabase.co';
const school='10000000-0000-4000-8000-000000000001', application='20000000-0000-4000-8000-000000000001';
const config={enabled:true,origin,apiOrigin:host};

test('real workspace Recruitment wires only the staged AAL2 Owner view to a pinned hire request',async()=>{
 const text=await readFile(new URL('../workspace.js',import.meta.url),'utf8');
 const from=text.indexOf(" if(name==='Recruitment'");
 const to=text.indexOf(" if(state.branch&&branchTools",from);
 assert.ok(from>=0&&to>from);
 const entry=text.slice(from,to).replaceAll(/import\('\.\/([^']+)'\)/g,"fixtures['$1']");
 const runEntry=new Function('name','role','state','run','still','fixtures','screen','title','document','cfg','window','rpc','api','ApiError','host','claims','uuid','nameError',
  'return (async()=>{'+entry+'})();');
 let props=null,call=null,cvCall=null;
 const fixture={
   'school-recruitment.mjs?v=verified-hire-stage-2':{mountSchoolRecruitment:async(_,opts)=>{props=opts;}},
   'school-hire-staging.mjs?v=2':{stagedHireAction,stagedCvAction},
 };
 async function run({site=origin,project=host,option=config,roleName='owner',aal='aal2',branch=null}={}){
  const state={school:{id:school},account:{id:'owner-fixture'},screen:'Recruitment',token:'fixture',branch};
  await runEntry(state.screen,(...allowed)=>allowed.includes(roleName),state,{},()=>true,fixture,{append(){}},()=>'Recruitment', {createElement:()=>({})},
   {stagedVerifiedHiring:option,stagedRecruitmentCv:option},{location:{origin:site}},(...args)=>{cvCall=args;},(...args)=>{call=args;},Error,project,()=>({aal}),()=>true,String);
  return state;
 }
 for(const options of [{option:null},{roleName:'administrator'},{aal:'aal1'},{branch:{id:'branch'}},
  {site:'https://schools-workspace-live.pages.dev',option:{...config,origin:'https://schools-workspace-live.pages.dev'}},
  {project:'https://rjtqpzdybheyvbobelml.supabase.co',option:{...config,apiOrigin:'https://rjtqpzdybheyvbobelml.supabase.co'}}]){
  await run(options);assert.equal(props.hire,null);
 }
 for(const options of [{option:null},{branch:{id:'branch'}},{site:'https://schools-workspace-live.pages.dev'},{project:'https://rjtqpzdybheyvbobelml.supabase.co'}]){
  await run(options);assert.equal(props.downloadCv,null);
 }
 await run({roleName:'administrator',aal:'aal1'});
 assert.equal(props.hire,null);
 await props.downloadCv({application_id:application,school_id:'ignored'});
 assert.deepEqual(cvCall,['schools_manage_recruitment',{p_school_id:school,p_action:'download_cv',p_input:{id:application}}]);
 assert.throws(()=>props.call('download_cv',{id:application}));
 const s=await run();
 await props.hire({application_id:application,email:'ignored@example.invalid',role:'owner'});
 assert.deepEqual(call,['/functions/v1/schools-onboarding-invites',{method:'POST',body:{kind:'hire',school_id:school,application_id:application},timeoutMs:45000}]);
 s.account={id:'someone-else'};
 assert.throws(()=>props.hire({application_id:application}));
 assert.throws(()=>props.downloadCv({application_id:application}));
});
