import assert from 'node:assert/strict';
import test from 'node:test';
import {stagedAdmissionReview} from '../school-application-staging-review.mjs';
import {runSyntheticReceipt} from '../scripts/school-application-synthetic-receipts.mjs';

const origin='https://stage.example.test';
const apiOrigin='https://synthetic.supabase.co';
const config={enabled:true,origin,apiOrigin};
const id=n=>'10000000-0000-4000-8000-'+String(n).padStart(12,'0');
const [school,portalId,leaseId]=[1,2,3].map(id);

test('staff entry exists only in an explicitly matched staging school-wide Owner or Admin view',async()=>{
 for(const extra of [{config:null},{origin:'https://schools-workspace-live.pages.dev'},{ownerOrAdmin:false},{branch:id(4)},{current:()=>false},{apiOrigin:'https://rjtqpzdybheyvbobelml.supabase.co',config:{...config,apiOrigin:'https://rjtqpzdybheyvbobelml.supabase.co'}}]){
  assert.equal(stagedAdmissionReview({config,origin,apiOrigin,school,ownerOrAdmin:true,current:()=>true,call:()=>{throw Error('must not read');},...extra}),null);
 }
 let current=true;
 const requests=[];
 const call=stagedAdmissionReview({config,origin,apiOrigin,school,ownerOrAdmin:true,current:()=>current,call:params=>requests.push(params)});
 call({p_action:'list',p_offset:0,p_school_id:id(8)});
 assert.deepEqual(requests,[{p_action:'list',p_offset:0,p_school_id:school}]);
 assert.throws(()=>call({p_action:'hire'}));
 current=false;
 assert.throws(()=>call({p_action:'list'}));
});

test('synthetic receiver requires explicit test config and reserved recipient; nothing sensitive reaches diagnostics',async()=>{
 const actions=[];
 const lease={portalId,leaseId,attempt:1};
 const input={config:{...config,mode:'synthetic',schoolId:school},
  claim:async()=>{actions.push('claim');return lease;},
  prepare:async()=>({to:'fixture@example.invalid',kind:'admission',reference:'ADM-1234567ABCDEF012',token:'a'.repeat(64)}),
  sendFixture:async message=>{actions.push(message);return 'accepted';},
  finish:async(_,outcome)=>{actions.push(outcome);return true;}};
 assert.deepEqual(await runSyntheticReceipt({...input,config:null}),{status:'disabled'});
 assert.deepEqual(await runSyntheticReceipt({...input,config:{...input.config,origin:'https://schools-workspace-live.pages.dev'}}),{status:'disabled'});
 assert.deepEqual(actions,[]);
 const ok=await runSyntheticReceipt(input);
 assert.deepEqual(ok,{status:'accepted'});
 assert.equal(actions[1].url,origin+'/application-status.html#access='+'a'.repeat(64));
 assert.equal(actions[1].to,'fixture@example.invalid');
 const risky=await runSyntheticReceipt({...input,prepare:async()=>({to:'real@gmail.com',kind:'admission',reference:'ADM-1234567ABCDEF012',token:'a'.repeat(64)})});
 assert.deepEqual(risky,{status:'permanent_rejection'});
 assert.equal(actions.filter(x=>typeof x==='object').length,1);
});

test('known rejections keep retry disposition, failures of transport/finalization remain uncertain without rerunning the send',async()=>{
 const config2={...config,mode:'synthetic',schoolId:school};let sends=0,last='';
 const args={config:config2,claim:async()=>({portalId,leaseId,attempt:2}),
  prepare:async()=>({to:'fixture@example.invalid',kind:'job',reference:'JOB-1234567ABCDEF012',token:'b'.repeat(64)}),
  finish:async(_lease,outcome)=>{last=outcome;return true;}};
 assert.deepEqual(await runSyntheticReceipt({...args,sendFixture:async()=>{sends++;return 'retryable_rejection';}}),{status:'retryable_rejection'});
 assert.equal(last,'retryable_rejection');
 assert.deepEqual(await runSyntheticReceipt({...args,sendFixture:async()=>{sends++;throw Error('do not expose token');}}),{status:'unknown'});
 assert.equal(last,'unknown');
 assert.deepEqual(await runSyntheticReceipt({...args,finish:async()=>{throw Error('unknown write');},sendFixture:async()=>{sends++;return 'accepted';}}),{status:'unknown'});
 assert.equal(sends,3);
});

test('real workspace admissions entry keeps legacy review and calls new RPC only for staged school-wide staff',async()=>{
 const {readFile}=await import('node:fs/promises');
 const source=await readFile(new URL('../workspace.js',import.meta.url),'utf8');
 const start=source.indexOf(" if(name==='Online admissions enquiries'");
 const end=source.indexOf(" if(name==='Recruitment'",start);
 assert.ok(start>=0&&end>start,'The actual workspace admissions entry must be exercised');
 const entry=source.slice(start,end).replaceAll(/import\('\.\/([^']+)'\)/g,"fixtureImport('$1')");
 const compile=new Function('name','role','state','run','still','fixtureImport','screen','title','document','cfg','window','rpc','ApiError','host',
  'return (async()=>{'+entry+'})();');
 const requests=[];
 let mounted=null;
 const fixtures={
  'school-public-admissions-review.mjs?v=1':{mountPublicAdmissionsReview:async(_,opts)=>opts.call({p_offset:0})},
  'school-admissions-status-ui.mjs?v=1':{mountAdmissionsSchedule:async(_,opts)=>opts.call({p_open:null})},
  'school-application-staging-review.mjs?v=1':{stagedAdmissionReview},
  'school-verified-admissions.mjs?v=2':{mountVerifiedAdmissionsReview:async(_,opts)=>{mounted=opts;await opts.call({p_action:'list',p_offset:0});}},
 };
 const element=()=>({append(){},innerHTML:''});
 const run=async({site=origin,flag=config,branch=null,hasRole=true,service=apiOrigin}={})=>{
  const state={school:{id:school},account:{id:'fixture-admin'},screen:'Online admissions enquiries',branch};
  await compile(state.screen,()=>hasRole,state,{},()=>true,p=>fixtures[p],element(),()=>'enquiries',
   {createElement:element},{stagedAdmissionReview:flag},{location:{origin:site}},(...args)=>requests.push(args),Error,service);
  return state;
 };
 await run({flag:null});
 assert.deepEqual(requests.splice(0).map(x=>x[0]).sort(),['schools_public_admissions_schedule','schools_review_public_admissions']);
 assert.equal(mounted,null);
 await run({site:'https://schools-workspace-live.pages.dev',flag:{enabled:true,origin:'https://schools-workspace-live.pages.dev'}});
 assert.equal(requests.splice(0).some(x=>x[0]==='schools_verified_admissions_review'),false);
 const prod='https://rjtqpzdybheyvbobelml.supabase.co';
 await run({service:prod,flag:{...config,apiOrigin:prod}});
 assert.equal(requests.splice(0).some(x=>x[0]==='schools_verified_admissions_review'),false);
 await run({branch:{id:id(5)}});
 assert.equal(requests.splice(0).some(x=>x[0]==='schools_verified_admissions_review'),false);
 await run({hasRole:false});
 assert.deepEqual(requests,[]);
 const current=await run();
 assert.deepEqual(requests.find(x=>x[0]==='schools_verified_admissions_review')?.[1],{p_action:'list',p_offset:0,p_school_id:school});
 current.school={id:id(6)};
 assert.throws(()=>mounted.call({p_action:'list',p_offset:0}));
});
