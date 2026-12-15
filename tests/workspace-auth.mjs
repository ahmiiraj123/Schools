import { readFileSync } from 'node:fs';
import assert from 'node:assert/strict';
const app=readFileSync(new URL('../workspace.js',import.meta.url),'utf8');
const el=()=>({events:{},textContent:'',innerHTML:'',value:'',open:false,
  addEventListener(n,f){this.events[n]=f},setAttribute(){},focus(){},reset(){},
  replaceChildren(){this.innerHTML=''},showModal(){this.open=true},close(){this.open=false;this.events.close?.({})},append(){},style:{},
  querySelector(s){return (this.lookup??={})[s]??=el()},classList:{toggle(){},contains(){return false}},
  scrollIntoView(){},
});
const nodes={},$=id=>nodes[id]??=el(),document={addEventListener(){},getElementById:$,createElement:()=>el()};
const origin='https://fixture.supabase.co';
const window={SCHOOLS_PILOT:{url:origin,key:'sb_publishable_fixture'}};
const requests=[];
let role='owner', memberships=true, expire=false, useMfa=false, emptyDirectory=false, isPlatform=false, hasResponse=false, hasFeedback=false;
const jsonResponse=(status,data)=>new Response(JSON.stringify(data),{status});
const fetch=async (url,options)=>{
  const path=url.slice(origin.length);requests.push({path,...options});
  if(path.includes('grant_type=password'))return jsonResponse(200,{access_token:'aal1',expires_in:10,user:{factors:useMfa?[{id:'factor',status:'verified',factor_type:'totp'}]:[]}});
  if(path==='/auth/v1/user')return jsonResponse(200,{id:'account',factors:useMfa?[{status:'verified',factor_type:'totp'}]:[]});
  if(path.endsWith('/challenge'))return jsonResponse(200,{id:'challenge'});
  if(path.endsWith('/verify'))return jsonResponse(200,{access_token:'aal2',expires_in:10});
  if(path.endsWith('/factors')&&options.method==='POST')return jsonResponse(200,{id:'setup',totp:{secret:'TEMP_FIXTURE'}});
  if(path.startsWith('/rest/v1/schools?'))return jsonResponse(200,memberships?[{id:'tenant-a',name:'Authorised school'},{id:'tenant-b',name:'Extra school'}]:[]);
  if(path.includes('school_memberships?'))return jsonResponse(200,memberships?[{school_id:'tenant-a',role,active:true}]:[]);
  if(path.includes('schools_platform_schools'))return isPlatform?jsonResponse(200,[{id:'tenant-a',name:'Platform fixture',slug:'fixture',status:'active'}]):jsonResponse(403,{code:'42501'});
  if(expire)return jsonResponse(401,{code:'mock'});
  if(path.includes('school_assignments'))return jsonResponse(200,[{id:'assignment',class_id:'one',title:'Fictional activity',published:true,due_at:'2099-01-02T14:00:00Z'}]);
  if(path.includes('school_assignment_submissions')){
    if(options.method==='POST')hasResponse=true;
    return jsonResponse(200,hasResponse?[{student_id:'00000000-0000-4000-8000-000000000001',response:'<Sample student response>'}]:[]);
  }
  if(path.includes('school_assignment_feedback')){
    if(options.method==='POST')hasFeedback=true;
    return jsonResponse(200,hasFeedback?[{student_id:'00000000-0000-4000-8000-000000000001',feedback:'<Private teacher note>'}]:[]);
  }
  if(path.includes('school_students'))return jsonResponse(200,[{id:'00000000-0000-4000-8000-000000000001',user_id:'account',display_name:'Fictional student',student_number:'ST-1',class_id:'one'}]);
  if(path.includes('schools_directory_choices'))return jsonResponse(200,emptyDirectory?[]:[{id:'student',display_name:'Fictional student'}]);
  if(path.includes('school_library_titles'))return jsonResponse(200,[{id:'title',title:'Fictional book',author:'Sample',archived:false}]);
  if(path.includes('school_library_copies'))return jsonResponse(200,[{id:'copy',title_id:'title',barcode:'BOOK-1',status:'available'}]);
  if(path.includes('school_transport_routes'))return jsonResponse(200,[{id:'route',name:'Demo route',vehicle_label:'School minibus',capacity:12}]);
  if(path.includes('school_transport_stops'))return jsonResponse(200,[{id:'stop',name:'First stop',route_id:'route',stop_order:1}]);
  if(path.includes('school_classes'))return jsonResponse(200,[{id:'one',name:'Year 8',branch_id:'first',academic_year:'2026'}]);
  if(path.includes('school_branches'))return jsonResponse(200,[{id:'first',name:'Main branch'}]);
  return jsonResponse(200,[]);
};
let membershipMount;
const mountPlanMock=async()=>({mountMembershipPlans:async (el,options)=>{membershipMount=options}});
const ctx=new Function('document','window','fetch','clearTimeout','setTimeout','FormData','mountPlanMock',
  app.replace("import('./school-memberships.mjs')","mountPlanMock()")+'\nreturn {state,submitLogin,submitMfa,openPage,submitRecord,resetSession,libraryDetails,routeDetails,homeworkDetails,switchTenant};'
)(document,window,fetch,()=>{},()=>0,class Stub{constructor(form){return Object.entries(form.data)}},mountPlanMock);
const signin=async()=>{$('email').value='fixture@example.test';$('password').value='fixture';await ctx.submitLogin({preventDefault(){}})};
await signin();
await ctx.openPage('Attendance');
assert.equal(ctx.state.schools.length,1);
assert.equal(ctx.state.school.id,'tenant-a');
assert.match($('screen').innerHTML,/Fictional student/);
assert(requests.filter(r=>r.path.includes('school_students')).every(r=>r.path.includes('school_id=eq.tenant-a')));
assert(requests.some(r=>r.path.includes('/rest/v1/schools?')&&r.headers.Authorization==='Bearer aal1'));
assert.equal($('password').value,'');
const form=el();form.dataset={form:'attendance'};form.data={id:'student',status:'present'};
await ctx.submitRecord(form);
assert(requests.some(r=>r.path.includes('schools_set_attendance')&&JSON.parse(r.body).p_school_id==='tenant-a'));
await ctx.openPage('Library');await ctx.libraryDetails('title');
assert.match($('circulation').innerHTML,/BOOK-1/);assert.match($('circulation').innerHTML,/Check out a copy/);
await ctx.openPage('Transport');await ctx.routeDetails('route');
assert.match($('route-detail').innerHTML,/First stop/);assert.match($('route-detail').innerHTML,/Allocate a student/);
const routeRequest=requests.find(r=>r.path.includes('school_transport_routes'));
assert.match(decodeURIComponent(routeRequest.path),/select=id,name,vehicle_label,capacity,driver_user_id/);
assert(requests.some(r=>r.path.includes('schools_directory_choices')&&JSON.parse(r.body).p_purpose==='library'));
assert(requests.some(r=>r.path.includes('schools_directory_choices')&&JSON.parse(r.body).p_purpose==='transport'));
ctx.resetSession();role='accountant';await signin();let financeStart=requests.length;await ctx.openPage('Fees & finance');
assert.match($('screen').innerHTML,/Issue invoice/);
assert(requests.slice(financeStart).some(r=>r.path.includes('schools_directory_choices')&&JSON.parse(r.body).p_purpose==='finance'));
assert(!requests.slice(financeStart).some(r=>r.path.includes('/school_students?')));
emptyDirectory=true;await ctx.openPage('Fees & finance');assert.match($('screen').innerHTML,/No eligible students/);assert.doesNotMatch($('screen').innerHTML,/Issue invoice/);emptyDirectory=false;
ctx.resetSession();role='student';await signin();await ctx.openPage('Attendance');
assert.doesNotMatch($('screen').innerHTML,/data-form="attendance"/);
await ctx.openPage('Library');await ctx.libraryDetails('title');assert.doesNotMatch($('circulation').innerHTML,/Check out a copy/);let previous=requests.length;await ctx.submitRecord(form);assert.equal(requests.length,previous);
await ctx.openPage('Learning');await ctx.homeworkDetails('assignment');
assert.match($('homework-details').innerHTML,/Submit your response/);
const homework=el();homework.dataset={form:'homeworkResponse'};homework.data={assignment:'assignment',student:'00000000-0000-4000-8000-000000000001',answer:'<Sample student response>'};
await ctx.submitRecord(homework);await ctx.homeworkDetails('assignment');
assert.match($('homework-details').innerHTML,/&lt;Sample student response&gt;/);assert.doesNotMatch($('homework-details').innerHTML,/Submit your response/);
ctx.resetSession();role='teacher';await signin();await ctx.openPage('Learning');await ctx.homeworkDetails('assignment');assert.match($('homework-details').innerHTML,/Give private feedback/);
homework.dataset.form='homeworkFeedback';homework.data.answer='<Private teacher note>';await ctx.submitRecord(homework);await ctx.homeworkDetails('assignment');
assert.match($('homework-details').innerHTML,/&lt;Private teacher note&gt;/);assert.doesNotMatch($('homework-details').innerHTML,/Give private feedback/);
ctx.resetSession();role='parent';await signin();await ctx.openPage('Learning');await ctx.homeworkDetails('assignment');assert.match($('homework-details').innerHTML,/Private feedback/);assert.doesNotMatch($('homework-details').innerHTML,/Give private feedback|Submit your response/);
assert(!($('nav').innerHTML.includes('School membership')));
ctx.resetSession();role='owner';await signin();await ctx.openPage('School membership');assert.equal(membershipMount.schoolId,'tenant-a');assert.equal(membershipMount.platform,false);
const oldMount=membershipMount;await ctx.openPage('Attendance');await assert.rejects(async()=>oldMount.rpc('schools_current_plan',{p_school_id:'tenant-a'}));
ctx.resetSession();isPlatform=true;await signin();ctx.switchTenant('_platform');await ctx.openPage('Membership plans');
assert.equal(membershipMount.platform,true);assert.equal(membershipMount.schoolId,null);isPlatform=false;
ctx.resetSession();memberships=false;await signin();assert.match($('screen').innerHTML,/No school access yet/);
ctx.resetSession();memberships=true;role='owner';useMfa=true;await signin();
assert($('mfa').open);assert.equal(ctx.state.token,'');
$('factor').value='factor';$('code').value='100001';
await ctx.submitMfa({preventDefault(){}});
assert.equal(ctx.state.token,'aal2');assert.equal($('code').value,'');
ctx.resetSession();useMfa=false;await signin();await $('set-authenticator').events.click();
assert.equal($('setup-secret').textContent,'TEMP_FIXTURE');
$('mfa-setup').close();assert.equal($('setup-secret').textContent,'');
expire=true;await ctx.openPage('Students');assert.equal($('screen').hidden,true);assert.equal(ctx.state.token,'');
console.log('Schools workspace auth, MFA, tenant, policy-facing action and expiry fixture checks passed.');
