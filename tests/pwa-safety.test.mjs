import {readFileSync} from 'node:fs';
import assert from 'node:assert/strict';
import vm from 'node:vm';

const load=(p)=>readFileSync(p,'utf8');
const manifest=JSON.parse(load('manifest.webmanifest'));
const origin='https://example.com/Schools/';
assert.equal(new URL(manifest.start_url,origin).href,origin+'app.html');
assert.equal(new URL(manifest.scope,origin).href,origin);
assert.equal(manifest.display,'standalone');
for(const item of manifest.icons){
 const b=readFileSync(item.src);
 assert.equal(b.subarray(1,4).toString(),'PNG');
 assert.equal(`${b.readUInt32BE(16)}x${b.readUInt32BE(20)}`,item.sizes);
}
const app=load('app.html');
for(const p of ['account-redirect.js','account.html','pwa.js','manifest.webmanifest','schools-install','apple-touch-icon'])assert.ok(app.includes(p));
let handler,called=0,fail=false,res;
vm.runInNewContext(load('sw.js'),{self:{registration:{scope:origin},addEventListener:(key,cb)=>{assert.equal(key,'fetch');handler=cb}},URL,Response,
 fetch:async (req,options)=>{called++;assert.equal(options.cache,'no-store');if(fail)throw new Error('offline');return new Response('Fetched only from network')}});
function event(url,mode='navigate',method='GET'){res=undefined;handler({request:{url,mode,method},respondWith:r=>{res=r}});return res;}
for(const req of [[origin+'app.html?code=fake'],[origin+'account.html'],[origin+'workspace.js','cors'],['https://api.example.com/rest/v1/schools','cors'],['https://api.example.com/auth/v1/token','cors','POST'],['https://example.com/Other/app.html'],[origin+'app.html','navigate','POST']])assert.equal(event(...req),undefined);
assert.equal(called,0);
assert.equal(await (await event(origin+'app.html')).text(),'Fetched only from network');
fail=true;
const fallback=await event(origin+'app.html');
assert.equal(fallback.status,503);
assert.equal(fallback.headers.get('Cache-Control'),'no-store');
assert.match(await fallback.text(),/not saved for offline use/);

function boot(userAgent, standalone=false){
 let click;const events={};const h={hidden:true};
 const b={hidden:true,addEventListener:(key,cb)=>{assert.equal(key,'click');click=cb}};
 const navigator={userAgent,standalone,maxTouchPoints:0,serviceWorker:{register:async(p,o)=>{assert.equal(p,'./sw.js');assert.equal(o.scope,'./')}}};
 const env={navigator,matchMedia:()=>({matches:standalone}),document:{getElementById:id=>id==='schools-install'?b:h},window:{isSecureContext:true,addEventListener:(k,cb)=>events[k]=cb}};
 vm.runInNewContext(load('pwa.js'),env);
 return {b,h,events,click};
}
const desktop=boot('Chrome');assert.ok(desktop.b.hidden);
desktop.events.beforeinstallprompt({preventDefault(){},prompt:async()=>{},userChoice:Promise.resolve({outcome:'accepted'})});
assert.ok(!desktop.b.hidden);await desktop.click();assert.ok(desktop.b.hidden);
const ios=boot('iPhone');assert.ok(!ios.b.hidden);await ios.click();assert.match(ios.h.textContent,/Add to Home Screen/);
assert.ok(boot('iPhone',true).b.hidden);
console.log('Manifest, icons, install UI, and cache-free offline route passed');
