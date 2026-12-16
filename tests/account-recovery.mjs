import { readFileSync } from 'node:fs';
import assert from 'node:assert/strict';
const read=path=>readFileSync(new URL('../'+path,import.meta.url),'utf8');
const source=read('account.js'), router=read('account-redirect.js'), html=read('account.html');
const origin='https://ahmiiraj123.github.io';
const base=origin+'/Schools/account.html', app=origin+'/Schools/app.html';
const cloud='https://schools-workspace-live.pages.dev', cloudBase=cloud+'/account', cloudApp=cloud+'/app';
const jwt='ABCDEFGHIJKL.MNOPQRSTUVWXYZ.AllMockNoSecret';
const mockKey='sb_publishable_fixture';
const project='https://rjtqpzdybheyvbobelml.supabase.co';
const make=()=>({events:{},button:{disabled:false},hidden:true,textContent:'',value:'',
 addEventListener(k,f){this.events[k]=f},querySelector(){return this.button},checkValidity(){return true},
 reportValidity(){return true},focus(){},reset(){this.resetCalled=true}});
function attach(fragment='',search='',responses=[],host=origin,path='/Schools/account.html'){
 const calls=[],changes=[], nodes={},events={};
 const loc={origin:host,pathname:path,search,hash:fragment,replace(v){changes.push(v)}};
 const history={replaceState(_a,_b,v){changes.push(v);loc.hash='';loc.search=''}};
 const $=id=>nodes[id]??=make();
 const fetch=async (url,options)=>{
  calls.push({url,...options,body:options.body===undefined?undefined:JSON.parse(options.body)});
  const value=responses.shift(); if(value instanceof Error)throw value;
  return {ok:value.status<400,status:value.status,json:async()=>value.body};
 };
 new Function('document','window','history','location','fetch',source)(
  {getElementById:$},{SCHOOLS_PILOT:{url:project,key:mockKey},addEventListener(k,f){events[k]=f}},history,loc,fetch);
 const event={preventDefault(){}};
 return {$,calls,changes,events,set:async (pass='fixture-only-Please01',confirm=pass)=>{
  $('account-password').value=pass;$('account-confirm').value=confirm;
  await $('password-form').events.submit?.(event);
 },recover:async()=>{$('account-email').value='fixture@example.test';await $('recovery-form').events.submit?.(event);}};
}
const permitted={'status':200,body:{id:'mockjoe'}};
const done={status:204,body:null};
const implicit=attach('#type=invite&access_token='+jwt+'&refresh_token=not-read&redirect_to=https://outside.test/x','',[permitted,permitted,done]);
assert.deepEqual(implicit.changes,[base]);
assert.equal(implicit.calls.length,0);
assert.equal(implicit.$('password-form').hidden,false);
await implicit.set();
assert.equal(implicit.calls.map(x=>x.method).join(','),'GET,PUT,POST');
assert.equal(implicit.calls[1].url,project+'/auth/v1/user');
assert.equal(implicit.calls[1].headers.Authorization,'Bearer '+jwt);
assert.deepEqual(implicit.calls[1].body,{password:'fixture-only-Please01'});
assert.equal(implicit.calls[2].url,project+'/auth/v1/logout?scope=global');
assert(implicit.calls.every(r=>r.referrerPolicy==='no-referrer'&&r.credentials==='omit'&&r.redirect==='error'));
assert.equal(implicit.$('password-form').hidden,true);
assert.equal(implicit.$('account-password').value,'');
assert.match(implicit.$('account-title').textContent,/Password saved/);
const hashToken=attach('#type=recovery&token_hash=abcdefghijlmnopqrstuv','',[{status:200,body:{access_token:jwt}},permitted,permitted,done]);
assert.equal(hashToken.calls.length,0);
await hashToken.set();
assert.deepEqual(hashToken.calls[0].body,{type:'recovery',token_hash:'abcdefghijlmnopqrstuv'});
assert.equal(hashToken.calls[0].url,project+'/auth/v1/verify');
assert.equal(hashToken.calls[0].headers.Authorization,undefined);
assert.equal(hashToken.calls[1].headers.Authorization,'Bearer '+jwt);
for(const [fragment,query] of [
 ['#type=signup&access_token='+jwt,''],
 ['#type=recovery&type=invite&access_token='+jwt,''],
 ['#type=invite&access_token='+jwt+'&expires_at=1000000000',''],
 ['#type=recovery&access_token='+jwt+'&token_hash=abcdefghijklmnop',''],
 ['','?type=invite&access_token='+jwt]
]){
 const test=attach(fragment,query);assert.equal(test.$('password-form').hidden,true);assert.deepEqual(test.changes,[base]);
 await test.set();assert.equal(test.calls.length,0);
}
const bad=attach('#type=recovery&access_token='+jwt,'',[{status:401,body:{message:'private provider detail'}}]);
await bad.set();assert.equal(bad.calls.length,1);
assert.match(bad.$('account-status').textContent,/invalid or expired/);
assert.doesNotMatch(bad.$('account-status').textContent,/private provider/);
const mismatch=attach('#type=invite&access_token='+jwt);await mismatch.set('fixture-only-Please01','fixture-wrong-Please01');assert.equal(mismatch.calls.length,0);
const resetOK=attach('','',[{status:200,body:{}}]), resetDenied=attach('','',[{status:429,body:{error:'private'}}]);
await resetOK.recover();await resetDenied.recover();
assert.equal(resetOK.calls[0].url,project+'/auth/v1/recover?redirect_to='+encodeURIComponent(base));
assert.deepEqual(resetOK.calls[0].body,{email:'fixture@example.test'});
assert.equal(resetOK.calls[0].headers.Authorization,undefined);
assert.equal(resetOK.$('account-status').textContent,resetDenied.$('account-status').textContent);
const foreign=attach('#type=invite&access_token='+jwt,'',[],'https://other.example.test');assert.deepEqual(foreign.changes,[]);assert.equal(foreign.calls.length,0);
const gone=attach('#type=invite&access_token='+jwt);gone.events.pagehide();await gone.set();assert.equal(gone.calls.length,0);
function route(hash,search='',host=origin,path='/Schools/app.html'){
 const result=[];const l={hash,search,origin:host,pathname:path,replace(v){result.push(v);}};
 new Function('location','history',router)(l,{replaceState(_a,_b,v){result.push(v);l.hash='';}});
 return result;
}
assert.deepEqual(route('#type=invite&access_token='+jwt+'&redirect_to=https://outside.test&refresh_token=notforwarded'),[app,base+'#type=invite&access_token='+jwt]);
assert.deepEqual(route('#error=access_denied&error_description=private'),[app,base+'#link_unavailable']);
assert.deepEqual(route('#type=invite&access_token='+jwt+'&access_token='+jwt),[app]);
assert.deepEqual(route('','?access_token='+jwt),[app]);
for(const path of ['/account','/account.html']){
 const cloudInvite=attach('#type=invite&access_token='+jwt,'',[permitted,permitted,done],cloud,path);
 assert.deepEqual(cloudInvite.changes,[cloudBase]);assert.equal(cloudInvite.$('password-form').hidden,false);
 await cloudInvite.set();assert.equal(cloudInvite.calls[1].method,'PUT');
 const cloudReset=attach('','',[permitted],cloud,path);
 await cloudReset.recover();assert.equal(cloudReset.calls[0].url,project+'/auth/v1/recover?redirect_to='+encodeURIComponent(cloudBase));
}
const cloudForeign=attach('#type=invite&access_token='+jwt,'',[],'https://other.pages.dev','/account');
assert.deepEqual(cloudForeign.changes,[]);assert.equal(cloudForeign.calls.length,0);
assert.deepEqual(route('#type=invite&access_token='+jwt+'&redirect_to=https://outside.test','',cloud,'/app.html'),[cloudApp,cloudBase+'#type=invite&access_token='+jwt]);
assert.deepEqual(route('#type=invite&access_token='+jwt,'?token=unsafe',cloud,'/app'),[cloudApp]);
assert.deepEqual(route('#type=invite&access_token='+jwt,'','https://other.pages.dev','/app'),[]);
assert.match(html,/name="referrer" content="no-referrer"/);assert.match(html,/form-action 'none'/);assert.match(html,/connect-src https:\/\/rjtqpzdybheyvbobelml\.supabase\.co/);
assert.doesNotMatch(html,/<script[^>]+src="https:/);
console.log('Account recovery fixtures passed: redirect, implicit + hash flows, generic email outcome, no remote navigation, validation and secret handling.');
