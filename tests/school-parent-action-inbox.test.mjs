import assert from 'node:assert/strict';
import test from 'node:test';
import {loadParentActionInbox,mountParentActionInbox} from '../school-parent-action-inbox.mjs';

const id=n=>('00000000-0000-4000-8000-'+String(n).padStart(12,'0'));
const school=id(10),guardian=id(11),otherSchool=id(12),otherGuardian=id(13),a=id(1),b=id(2),c=id(3);
const now=Date.parse('2026-12-20T12:00:00Z'), future='2026-12-21T13:30:00+00:00';
const totals=(outstanding_minor,currency='GBP')=>({currency,minor_digits:2,outstanding_minor});
const bill=(outstanding_minor,due_date,currency='GBP')=>({currency,minor_digits:2,outstanding_minor,due_date});
const meeting=(id_,student_id,over={})=>({id:id(id_),student_id,school_id:school,guardian_user_id:guardian,starts_at:future,status:'confirmed',...over});
const children=[{id:a,display_name:'<Alex>'},{id:b,display_name:'Bella'}];
const defaults={
 school,guardian,now,current:()=>true,loadChildren:async()=>children,
 loadFees:async student=>student===a?
  {totals:[totals('15000'),totals('8000','EUR')],bills:[bill(6000,'2026-12-18'),bill(9000,'2026-12-21'),bill(5000,'2026-12-30','EUR')],has_more:true}:
  {totals:[totals('0')],bills:[],has_more:false},
 loadMeetings:async()=>[meeting(101,b),meeting(101,b),meeting(102,c),
  meeting(103,b,{school_id:otherSchool}),meeting(104,a,{guardian_user_id:otherGuardian}),
  meeting(105,a,{status:'requested'}),meeting(106,a,{status:'cancelled'}),meeting(107,a,{starts_at:'2026-12-20T11:59:59Z'}),
  meeting(108,a,{starts_at:'2026-12-20T12:00:00Z'})]
};

test('offers only outstanding fees and confirmed future meetings for verified linked children',async()=>{
 const seen=[];
 const data=await loadParentActionInbox({...defaults,loadFees:async student=>{seen.push(student);return defaults.loadFees(student);}});
 assert.deepEqual(seen,[a,b]);
 assert.deepEqual(data.fees.map(({child,currency,minor,dueDate})=>[child,currency,minor,dueDate]),[
  ['<Alex>','GBP',15000,'2026-12-18'],['<Alex>','EUR',8000,null]
 ]);
 assert.deepEqual(data.meetings.map(({child,date})=>[child,date]),[['Bella',Date.parse(future)]]);
 assert.deepEqual(data.unavailable,[]);
});

test('fee and meeting outages are independent, and revoked child fees disclose nothing',async()=>{
 const denied=Object.assign(new Error('Sensitive server message'),{status:403});
 let data=await loadParentActionInbox({...defaults,loadFees:async student=>student===b?Promise.reject(denied):defaults.loadFees(student)});
 assert.equal(data.fees.length,2);
 assert.deepEqual(data.meetings,[]);
 assert.deepEqual(data.unavailable,['fees']);
 data=await loadParentActionInbox({...defaults,loadMeetings:async()=>{throw Error('Internal error');}});
 assert.equal(data.fees.length,2);
 assert.deepEqual(data.unavailable,['meetings']);
 data=await loadParentActionInbox({...defaults,loadFees:async()=>{throw Error('Internal error');}});
 assert.equal(data.meetings.length,1);
 assert.deepEqual(data.unavailable,['fees']);
});

test('null, no children, revoked screen, and disabled features do not fetch actions',async()=>{
 let calls=0,active=true;
 const options={...defaults,loadFees:async()=>{calls++;return {};},loadMeetings:async()=>{calls++;return [];}};
 assert.deepEqual((await loadParentActionInbox({...options,loadChildren:async()=>[]})).childCount,0);
 await assert.rejects(loadParentActionInbox({...options,loadChildren:async()=>null}));
 assert.equal(await loadParentActionInbox({...options,current:()=>active,loadChildren:async()=>{active=false;return children;}}),null);
 assert.equal(await loadParentActionInbox({...options,current:()=>false}),null);
 assert.equal((await loadParentActionInbox({...options,loadFees:null,loadMeetings:null})).childCount,2);
 assert.equal(calls,0);
});

test('does not infer due dates from an incomplete or contradictory ledger',async()=>{
 const data=await loadParentActionInbox({...defaults,loadFees:async()=>({
  totals:[totals('100')],bills:[bill(150,'2026-12-20'),bill(-50,'2026-12-19')],has_more:false
 })});
 assert.ok(data.fees.every(row=>row.dueDate===null));
 const malformed=await loadParentActionInbox({...defaults,loadFees:async()=>({totals:[totals('9e6')],bills:[]})});
 assert.deepEqual(malformed.fees,[]);
 assert.deepEqual(malformed.unavailable,['fees']);
});

const element=(tag='root')=>({tag,children:[],listeners:{},attrs:{},textContent:'',setAttribute(k,v){this.attrs[k]=v;},
 addEventListener(k,v){this.listeners[k]=v;},append(...a){this.children.push(...a);},
 replaceChildren(...a){this.children=a;},focus(){this.focused=true;}});
const tree=n=>[n,...n.children.flatMap(tree)];
test('inbox view labels linked children safely, offers existing destinations, and ignores stale actions',async()=>{
 const root=element(),doc={head:element('head'),createElement:element,querySelector:()=>null};
 root.ownerDocument=doc;
 let active=true;const paths=[];
 await mountParentActionInbox(root,{...defaults,current:()=>active,go:p=>paths.push(p)});
 const contents=tree(root);
 assert.ok(contents.some(n=>n.textContent==='<Alex>'));
 assert.ok(contents.some(n=>n.textContent==='Bella'));
 assert.ok(!contents.some(n=>n.tag==='a'||n.textContent.includes('unread')));
 const fee=contents.find(n=>n.tag==='button'&&n.textContent==='Review fees');
 const meetingButton=contents.find(n=>n.tag==='button'&&n.textContent==='Open appointments');
 fee.listeners.click();
 meetingButton.listeners.click();
 active=false;fee.listeners.click();
 assert.deepEqual(paths,['Fees & finance','Family services']);
});
