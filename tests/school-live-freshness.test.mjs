import assert from 'node:assert/strict';
import {test} from 'node:test';
import {createWorkspaceFreshness} from '../school-live-freshness.mjs';

function rig({hidden=false,pollMs=1000,maxPollMs=4000,minGapMs=300,timeoutMs=800,queue=[]}={}){
 const doc=new EventTarget(),win=new EventTarget();
 doc.hidden=hidden;win.navigator={onLine:true};
 let t=0,next=0,scope={schoolId:'school-A',accountId:'account-A',viewKey:'dashboard',token:'must-not-leak'},safe=true;
 const timers=new Map(),reads=[],writes=[];
 const coordinator=createWorkspaceFreshness({
  getScope:()=>scope,mayRefresh:()=>safe,
  read:params=>{reads.push(params);const item=queue.shift();return typeof item==='function'?item(params):item??{stamp:'fixed',data:null};},
  apply:x=>{writes.push(x);},document:doc,window:win,now:()=>t,
  setTimer:(fn,ms)=>{const id=++next;timers.set(id,{at:t+ms,fn});return id;},
  clearTimer:id=>timers.delete(id),pollMs,maxPollMs,minGapMs,timeoutMs
 });
 async function advance(ms){
  const to=t+ms;
  while(true){
   const ready=[...timers.entries()].filter(([,v])=>v.at<=to).sort((a,b)=>a[1].at-b[1].at)[0];
   if(!ready)break;
   t=ready[1].at;timers.delete(ready[0]);ready[1].fn();
   await Promise.resolve();await Promise.resolve();await Promise.resolve();
  }
  t=to;await Promise.resolve();await Promise.resolve();
 }
 return {coordinator,doc,win,reads,writes,advance,timers,setScope:x=>{scope=x;},setSafe:x=>{safe=x;}};
}
const emit=(node,name)=>node.dispatchEvent(new Event(name));

test('hidden tabs have no polling; a visible tab reads only a whitelisted account/school/view scope and backs off on unchanged stamps',async()=>{
 const r=rig({hidden:true,queue:[{stamp:'fixed',data:1},{stamp:'fixed',data:1},{stamp:'new',data:2}]});
 r.coordinator.start();r.coordinator.seed('fixed');await r.advance(5000);
 assert.equal(r.reads.length,0);assert.equal(r.timers.size,0);
 r.doc.hidden=false;emit(r.doc,'visibilitychange');await r.advance(0);
 assert.equal(r.reads.length,1);assert.deepEqual(r.reads[0].scope,{schoolId:'school-A',accountId:'account-A',viewKey:'dashboard'});
 assert.equal(r.writes.length,0);
 await r.advance(1249);assert.equal(r.reads.length,1);
 await r.advance(1);assert.equal(r.reads.length,2);
 await r.advance(1562);assert.equal(r.reads.length,2);
 await r.advance(1);assert.equal(r.reads.length,3);
 assert.deepEqual(r.writes.map(r=>r.data),[2]);
 r.doc.hidden=true;emit(r.doc,'visibilitychange');await r.advance(12000);
 assert.equal(r.reads.length,3);assert.equal(r.timers.size,0);r.coordinator.stop();
});

test('refreshes are suspended while unsafe and stale data never applies after a form becomes dirty',async()=>{
 let complete;
 const r=rig({queue:[()=>new Promise(resolve=>{complete=resolve;}),{stamp:'fresh',data:'saved result'}]});
 r.setSafe(false);r.coordinator.start();await r.advance(0);assert.equal(r.reads.length,0);
 r.setSafe(true);r.coordinator.requestRefresh('change');await r.advance(0);assert.equal(r.reads.length,1);
 r.setSafe(false);complete({stamp:'stale',data:'do not replace draft'});await r.advance(0);assert.equal(r.writes.length,0);
 r.coordinator.requestRefresh('focus');await r.advance(500);assert.equal(r.reads.length,1);
 r.setSafe(true);r.coordinator.requestRefresh('change');await r.advance(0);
 assert.deepEqual(r.writes.map(r=>r.data),['saved result']);r.coordinator.stop();
});

test('changing school/account/view aborts old reads; late old data and hidden in-flight requests cannot replace the active view',async()=>{
 let old,hidden;
 const r=rig({queue:[()=>new Promise(resolve=>{old=resolve;}),{stamp:'same',data:'school B'},()=>new Promise(resolve=>{hidden=resolve;})]});
 r.coordinator.start();await r.advance(0);
 const oldSignal=r.reads[0].signal;
 r.setScope({schoolId:'school-B',accountId:'account-B',viewKey:'report'});
 r.coordinator.syncScope();assert.equal(oldSignal.aborted,true);await r.advance(0);
 assert.deepEqual(r.writes.map(x=>x.data),['school B']);
 old({stamp:'late',data:'leak'});await r.advance(0);
 assert.deepEqual(r.writes.map(x=>x.data),['school B']);
 r.coordinator.requestRefresh('manual');await r.advance(300);
 r.doc.hidden=true;emit(r.doc,'visibilitychange');assert.equal(r.reads.at(-1).signal.aborted,true);
 hidden({stamp:'hidden',data:'wrong'});await r.advance(0);
 assert.deepEqual(r.writes.map(x=>x.data),['school B']);assert.equal(r.timers.size,0);r.coordinator.stop();
});

test('focus/visibility events are coalesced, timeout backs off, and stop removes work and listeners',async()=>{
 const r=rig({queue:[()=>new Promise(()=>{}),{stamp:'reconnected',data:'after timeout'},()=>new Promise(()=>{})]});
 r.coordinator.start();await r.advance(0);
 for(let i=0;i<5;i++)emit(r.win,'focus');
 assert.equal(r.reads.length,1);
 await r.advance(799);assert.equal(r.reads[0].signal.aborted,false);
 await r.advance(1);assert.equal(r.reads[0].signal.aborted,true);
 await r.advance(1999);assert.equal(r.reads.length,1);
 await r.advance(1);assert.equal(r.reads.length,2);assert.equal(r.writes[0].data,'after timeout');
 for(let i=0;i<5;i++)emit(r.win,'focus');
 await r.advance(299);assert.equal(r.reads.length,2);
 await r.advance(1);assert.equal(r.reads.length,3);
 r.coordinator.stop();assert.equal(r.reads[2].signal.aborted,true);
 emit(r.win,'focus');emit(r.doc,'visibilitychange');await r.advance(12000);
 assert.equal(r.reads.length,3);assert.equal(r.timers.size,0);
});

test('a readiness guard defaults to no writes or reads and null scope stops scheduled polling',async()=>{
 const r=rig();
 r.coordinator.start();await r.advance(0);assert.equal(r.writes.length,1);
 r.setScope(null);r.coordinator.syncScope();
 await r.advance(10000);assert.equal(r.reads.length,1);assert.equal(r.timers.size,0);r.coordinator.stop();
 const noGuard=createWorkspaceFreshness({getScope:()=>({schoolId:'s',accountId:'a',viewKey:'v'}),read:()=>assert.fail('read'),apply:()=>assert.fail('apply')});
 noGuard.start();noGuard.stop();
});

test('offline suspends a read and online resumes without rendering its old result',async()=>{
 let complete;
 const r=rig({queue:[()=>new Promise(resolve=>{complete=resolve;}),{stamp:'online',data:'resumed'}]});
 r.coordinator.start();await r.advance(0);
 r.win.navigator.onLine=false;emit(r.win,'offline');
 assert.equal(r.reads[0].signal.aborted,true);
 complete({stamp:'offline',data:'stale'});await r.advance(9000);
 assert.equal(r.writes.length,0);assert.equal(r.timers.size,0);
 r.win.navigator.onLine=true;emit(r.win,'online');await r.advance(0);
 assert.deepEqual(r.writes.map(x=>x.data),['resumed']);r.coordinator.stop();
});
