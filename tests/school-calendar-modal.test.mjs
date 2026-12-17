import test from 'node:test';
import assert from 'node:assert/strict';

class Node{
 constructor(tag,doc){this.tag=tag;this.ownerDocument=doc;this.children=[];this.attrs={};this.events={};this.hidden=false;this.textContent='';}
 append(n){this.children.push(n);}
 replaceChildren(){this.children=[];}
 setAttribute(k,v){this.attrs[k]=v;}
 addEventListener(k,fn){this.events[k]=fn;}
 focus(){this.ownerDocument.focused=this;}
 showModal(){this.open=true;}
 close(){this.open=false;this.events.close?.();}
 click(){this.ownerDocument.downloaded=this.download;}
 remove(){}
}
const doc={createElement(tag){return new Node(tag,doc);}};
const collect=(n,fn)=>[...fn(n)?[n]:[],...n.children.flatMap(c=>collect(c,fn))];
const byText=(n,label)=>collect(n,c=>c.textContent===label)[0];
const tick=()=>new Promise(r=>setImmediate(r));
const token="verified-fixture";
const schoolId="11111111-1111-1111-1111-111111111111";
const today=new Date();
const date=(day,h)=>new Date(today.getFullYear(),today.getMonth(),day,h).toISOString();
const dateLabel=day=>new Intl.DateTimeFormat(undefined,{dateStyle:'full'}).format(new Date(today.getFullYear(),today.getMonth(),day));
globalThis.window={};await import('../school-calendar-progression.js');
async function fixture(roles,{rejectSave=false}={}){
 const root=doc.createElement('main'),calls=[];
 const original=globalThis.fetch;
 const rows=[{id:'x',title:'Existing event',starts_at:date(4,9),ends_at:date(4,10),published:true}];
 globalThis.fetch=async(url,options)=>{
  calls.push({url,options});const method=options.method;
  if(method==='GET')return {ok:true,json:async()=>[...rows]};
  if(method==='POST'&&rejectSave)return {ok:false,status:403,json:async()=>({})};
  if(method==='POST'){const item={id:'y',...JSON.parse(options.body)};rows.push(item);return {ok:true,json:async()=>[item]};}
  throw Error('Unexpected method');
 };
 const dispose=window.mountSchoolsCalendarProgression(root,{url:'https://test.supabase.co',key:'sb_publishable_test',token,schoolId,roles});
 await tick();return {root,calls,cleanup:()=>{dispose();globalThis.fetch=original;}};
}
const tile=(root,day)=>collect(root,n=>n.tag==='button'&&n.attrs['aria-label']?.startsWith(dateLabel(day)+','))[0];
test('owner adds another event in the same modal and month refresh retains date',async()=>{
 const {root,calls,cleanup}=await fixture(['owner']);
 try{
  const dialog=collect(root,n=>n.tag==='dialog')[0];
  assert.equal(collect(root,n=>n.tag==='form').length,1);assert.equal(collect(dialog,n=>n.tag==='form').length,1);
  assert.equal(byText(root,'Create event'),undefined);
  const day=tile(root,4);day.events.click();assert.ok(dialog.open);assert.ok(byText(dialog,'Existing event'));
  byText(dialog,'Add event on this date').events.click();assert.ok(dialog.open);
  const form=collect(dialog,n=>n.tag==='form')[0];assert.equal(form.hidden,false);
  const [title,start]=collect(form,n=>n.tag==='input');title.value='Another event';
  assert.match(start.value,/T09:00$/);assert.equal(new Date(start.value).getDate(),4);
  await form.events.submit({preventDefault(){}});await tick();
  assert.ok(dialog.open);assert.ok(byText(dialog,dateLabel(4)));assert.ok(byText(dialog,'Another event'));
  assert.match(day.attrs['aria-label'],/2 events$/);
  assert.equal(calls.filter(x=>x.options.method==='GET').length,2);
  assert.equal(JSON.parse(calls.find(x=>x.options.method==='POST').options.body).school_id,schoolId);
  byText(dialog,'Close').events.click();assert.equal(doc.focused,day);
 }finally{cleanup();}
});
test('student can view populated and empty dates without editor controls',async()=>{
 const {root,calls,cleanup}=await fixture(['student']);
 try{
  const dialog=collect(root,n=>n.tag==='dialog')[0];
  tile(root,4).events.click();assert.ok(dialog.open);assert.ok(byText(dialog,'Existing event'));
  assert.equal(byText(dialog,'Add event on this date'),undefined);assert.equal(byText(dialog,'Edit'),undefined);
  byText(dialog,'Close').events.click();tile(root,5).events.click();assert.ok(byText(dialog,'No events on this date.'));
  assert.ok(calls.every(c=>c.options.method==='GET'&&c.url.searchParams.get('school_id')==='eq.'+schoolId));
 }finally{cleanup();}
});
test('failed saves preserve entries and date; invalid dates do not reach the server',async()=>{
 const {root,calls,cleanup}=await fixture(['administrator'],{rejectSave:true});
 try{
  const dialog=collect(root,n=>n.tag==='dialog')[0];
  tile(root,4).events.click();byText(dialog,'Add event on this date').events.click();
  const form=collect(dialog,n=>n.tag==='form')[0], [name,start,end]=collect(form,n=>n.tag==='input');
  name.value='Keep this entry';const prev=start.value;
  start.value=start.value.replace(/T.*/,'T11:00');
  await form.events.submit({preventDefault(){}});
  assert.ok(byText(dialog,'End must be after start.'));assert.equal(calls.length,1);
  start.value=prev;await form.events.submit({preventDefault(){}});
  assert.ok(byText(dialog,'Couldn’t complete the request. Check the fields and your access.'));
  assert.ok(dialog.open);assert.equal(name.value,'Keep this entry');assert.equal(form.hidden,false);
  assert.ok(byText(dialog,dateLabel(4)));assert.equal(calls.length,2);
 }finally{cleanup();}
});

test('student can export a published event without an API write',async()=>{
 const {root,calls,cleanup}=await fixture(['student']);
 try{
  const dialog=collect(root,n=>n.tag==='dialog')[0];
  tile(root,4).events.click();
  const button=byText(dialog,'Add to calendar');
  assert.equal(button.type,'button');
  assert.equal(button.attrs['aria-label'],'Add Existing event to calendar');
  button.events.click();
  assert.equal(doc.downloaded,'school-event.ics');
  assert.ok(dialog.open);
  assert.ok(calls.every(c=>c.options.method==='GET'));
  byText(dialog,'Close').events.click();
  tile(root,5).events.click();
  assert.equal(byText(dialog,'Add to calendar'),undefined);
 }finally{cleanup();}
});
