import assert from 'node:assert/strict';
import {createHmac} from 'node:crypto';
import {readFileSync} from 'node:fs';
import {execFileSync} from 'node:child_process';
import {createHandler} from '../supabase/functions/schools-first-owner/handler.mjs';

const api='http://127.0.0.1:54321', mail='http://127.0.0.1:54324', expected='https://fixture.supabase.co';
const origin='https://schools-workspace-live.pages.dev', callback=origin+'/account';
const anon=process.env.SCHOOLS_LOCAL_ANON_KEY,service=process.env.SCHOOLS_LOCAL_SERVICE_KEY;
assert.ok(anon?.split('.').length===3&&service?.split('.').length===3);
const email='owner-provisioning-fixture@example.invalid', operator='operator-provisioning-fixture@example.invalid';
const school='51a6973a-3ed8-4149-8063-18767cb7a001', unrelated='51a6973a-3ed8-4149-8063-18767cb7a002';
const password='Isolated-Auth-Fixture-17!';
const uuid=/^[a-f0-9-]{36}$/;
const local=(url,options={})=>{
 const u=new URL(url);
 assert.equal(u.protocol,'http:');assert.equal(u.hostname,'127.0.0.1');assert.ok(['54321','54324'].includes(u.port));
 return fetch(u,{...options,redirect:'manual',signal:AbortSignal.timeout(15000)});
};
const auth=async(path,body,token,method='POST',key=anon)=>{
 const r=await local(api+'/auth/v1/'+path,{method,headers:{'content-type':'application/json',apikey:key,...(token?{authorization:'Bearer '+token}:{})},...(body===undefined?{}:{body:JSON.stringify(body)})});
 assert.ok(r.ok,'Local Auth failed '+path.split('?')[0]+' ('+r.status+')');
 return r.status===204?null:r.json();
};
function totp(secret){
 const alphabet='ABCDEFGHIJKLMNOPQRSTUVWXYZ234567',bytes=[];
 let carry=0,bits=0;
 for(const c of secret.toUpperCase().replace(/=+$/,'')){
  const n=alphabet.indexOf(c);assert.ok(n>=0);
  carry=(carry<<5)|n;bits+=5;if(bits>=8){bits-=8;bytes.push((carry>>>bits)&255)}
 }
 const tick=Buffer.alloc(8);
 tick.writeBigUInt64BE(BigInt(Math.floor(Date.now()/30000)));
 const mac=createHmac('sha1',Buffer.from(bytes)).update(tick).digest();
 return String((mac.readUInt32BE(mac.at(-1)&15)&0x7fffffff)%1000000).padStart(6,'0');
}
const op=await auth('admin/users',{email:operator,password,email_confirm:true},service,'POST',service);
assert.ok(uuid.test(op.id));
execFileSync('psql',['-h','127.0.0.1','-p','54322','-U','postgres','-d','postgres','-v','ON_ERROR_STOP=1','-c',
 "insert into public.schools(id,name,slug,status) values ('"+school+"','Owner fixture','owner-provisioning-fixture','active'),('"+unrelated+"','Other fixture','unrelated-owner-fixture','active'); insert into schools_private.platform_operators values ('"+op.id+"');"],
 {env:{...process.env,PGPASSWORD:'postgres'},stdio:'pipe'});
const signIn=await auth('token?grant_type=password',{email:operator,password});
const factor=await auth('factors',{factor_type:'totp',friendly_name:'Fixture authenticator'},signIn.access_token);
assert.ok(uuid.test(factor.id));
const challenge=await auth('factors/'+factor.id+'/challenge',{},signIn.access_token);
const verified=await auth('factors/'+factor.id+'/verify',{challenge_id:challenge.id,code:totp(factor.totp.secret)},signIn.access_token);
assert.equal(JSON.parse(Buffer.from(verified.access_token.split('.')[1],'base64url')).aal,'aal2');
let nativeInviteCount=0;
const handler=createHandler({supabaseUrl:expected,anonKey:anon,serviceKey:service,origin,redirectTo:callback,sendingEnabled:true,
 fetcher:(u,opt)=>{
  const url=new URL(u);assert.equal(url.origin,expected);
  if(url.pathname==='/auth/v1/invite')nativeInviteCount++;
  return local(api+url.pathname+url.search,opt);
 }});
function request(token,owner_email=email,school_id=school){
 return handler(new Request(origin+'/functions/v1/schools-first-owner',{method:'POST',headers:{origin,authorization:'Bearer '+token,'content-type':'application/json'},body:JSON.stringify({owner_email,school_id})}));
}
assert.equal((await request(signIn.access_token)).status,403);
const provision=await request(verified.access_token);
assert.equal(provision.status,201,(await provision.clone().json()).code);
assert.deepEqual(await provision.json(),{status:'invite_requested',school_id:school,email});
assert.equal((await request(verified.access_token)).status,201);
assert.equal(nativeInviteCount,1);
assert.equal((await request(verified.access_token,'other-owner@example.invalid')).status,409);
let found=null;
for(let attempt=0;attempt<45;attempt++){
 const list=await (await local(mail+'/api/v1/messages')).json();
 found=list.messages?.find(row=>row.To.some(x=>x.Address===email));if(found)break;
 await new Promise(r=>setTimeout(r,1000));
}
assert.ok(found,'Invitation not captured in local-only mail inbox');
const message=await (await local(mail+'/api/v1/message/'+found.ID)).json();
const escaped=(message.HTML??'')+' '+(message.Text??'');
const verify=escaped.replaceAll('&amp;','&').match(/https?:\/\/[^\s<>"']+/g)?.flatMap(s=>{try{return [new URL(s)]}catch{return []}}).find(x=>x.origin===api&&x.pathname==='/auth/v1/verify');
assert.equal(verify?.searchParams.get('type'),'invite');
assert.equal(verify?.searchParams.get('redirect_to'),callback);
const confirmation=await local(verify);
assert.ok([302,303].includes(confirmation.status));
const redirect=new URL(confirmation.headers.get('location'));
assert.equal(redirect.origin+redirect.pathname,callback);
const hash=new URLSearchParams(redirect.hash.slice(1));
assert.equal(hash.get('type'),'invite');
const ownerAccess=hash.get('access_token');
assert.ok(ownerAccess);
const owner=await auth('user',undefined,ownerAccess,'GET');
assert.equal(owner.email,email);
assert.ok(owner.email_confirmed_at);
const accountSource=readFileSync(new URL('../account.js',import.meta.url),'utf-8');
const authNodes={}, historyChanges=[];
const node=()=>({hidden:true,handlers:{},value:'',textContent:'',addEventListener(k,v){this.handlers[k]=v},querySelector(){return this.button??={disabled:false}},reset(){},reportValidity(){return true}});
const byId=id=>authNodes[id]??=node();
const loc={origin,pathname:redirect.pathname,hash:redirect.hash,search:redirect.search,replace(){throw Error('Unexpected network navigation')}};
const fakeHistory={replaceState(_a,_b,newUrl){historyChanges.push(newUrl);loc.hash='';loc.search=''}};
const forward=(url,opts)=>{
 const p=new URL(url);assert.equal(p.origin,'https://rjtqpzdybheyvbobelml.supabase.co');assert.ok(p.pathname.startsWith('/auth/v1/'));
 return local(api+p.pathname+p.search,{...opts,headers:{...opts.headers,apikey:anon}});
};
new Function('document','window','history','location','fetch',accountSource)({getElementById:byId},
 {SCHOOLS_PILOT:{url:'https://rjtqpzdybheyvbobelml.supabase.co',key:'sb_publishable_fixture'},addEventListener(){}},fakeHistory,loc,forward);
assert.deepEqual(historyChanges,[callback]);assert.equal(loc.hash,'');assert.equal(byId('password-form').hidden,false);
byId('account-password').value=password;byId('account-confirm').value=password;
await byId('password-form').handlers.submit({preventDefault(){}});
assert.equal(byId('account-title').textContent,'Password saved');
const ownerLogin=await auth('token?grant_type=password',{email,password});
assert.equal(ownerLogin.user.id,owner.id);
const memberships=await local(api+'/rest/v1/school_memberships?select=school_id,role,active',{headers:{apikey:anon,authorization:'Bearer '+ownerLogin.access_token}});
assert.equal(memberships.status,200);
assert.deepEqual(await memberships.json(),[{school_id:school,role:'owner',active:true}]);
console.log('Native Auth + local-only SMTP + Edge handler + school SQL: MFA, invite, idempotent replay, accepted password and exact owner school passed.');
