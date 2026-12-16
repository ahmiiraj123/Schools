import {readFileSync} from 'node:fs';
import {test} from 'node:test';
import assert from 'node:assert/strict';

const sessionModule=readFileSync(new URL('../tab-session.js',import.meta.url),'utf8');
const schoolsTabSession=new Function(sessionModule+'\nreturn schoolsTabSession;')();
const cloud='https://schools-workspace-live.pages.dev',supabase='https://schoolproject.supabase.co';
const jwt='aaa.bbb.ccc';
function browser(origin,type='reload'){
 const values=new Map(),win={location:{origin},performance:{getEntriesByType:()=>[{type}]},
  sessionStorage:{setItem:(k,v)=>values.set(k,v),getItem:k=>values.get(k),removeItem:k=>values.delete(k)}};
 win.top=win;return {win,values};
}
test('same-tab dedicated origin can restore an expired JWT for rotation for less than 24 offline hours',()=>{
 const {win}=browser(cloud);let now=1700000000000;
 const storage=schoolsTabSession(win,cloud,supabase,()=>now);
 const session={access_token:jwt,refresh_token:'rotate-this',expiresAt:now+3600000,lastOnline:now};
 storage.save(session);now+=23*3600000;assert.deepEqual(storage.restore(),session);
 now+=3600000;assert.equal(storage.restore(),null);
});
test('session persists neither on a shared origin nor in an iframe or unapproved authentication origin',()=>{
 for(const [origin,configured,backend,embedded] of [
  ['https://example.github.io','https://example.github.io',supabase,false],
  [cloud,'https://wrong.example',supabase,false],
  [cloud,cloud,'https://wrong.example',false],
  [cloud,cloud,supabase,true]
 ]){
  const {win,values}=browser(origin);if(embedded)win.top={};
  const storage=schoolsTabSession(win,configured,backend,()=>1000);
  storage.save({access_token:jwt,refresh_token:'rotate-this',expiresAt:2000,lastOnline:1000});
  assert.equal(values.size,0);assert.equal(storage.restore(),null);
 }
});
test('token rotation replaces prior secrets; explicit clear and normal navigation discard credentials',()=>{
 const {win,values}=browser(cloud);const storage=schoolsTabSession(win,cloud,supabase,()=>1000);
 storage.save({access_token:jwt,refresh_token:'old-secret',expiresAt:2000,lastOnline:1000});
 storage.save({access_token:jwt,refresh_token:'new-secret',expiresAt:3000,lastOnline:1000});
 assert.equal(storage.restore().refresh_token,'new-secret');assert.ok(![...values.values()][0].includes('old-secret'));
 win.performance.getEntriesByType=()=>[{type:'navigate'}];assert.equal(storage.restore(),null);assert.equal(values.size,0);
 win.performance.getEntriesByType=()=>[{type:'reload'}];
 storage.save({access_token:jwt,refresh_token:'new-secret',expiresAt:3000,lastOnline:1000});storage.clear();
 assert.equal(storage.restore(),null);
});
