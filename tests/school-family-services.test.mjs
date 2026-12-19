import test from 'node:test';
import assert from 'node:assert/strict';
import {groupFamilyAppointments,renderFamilyServices,attachFamilyServicesStyles} from '../school-family-services.mjs';
const date='2026-03-29T23:10:00Z'; // Monday 00:10 in London, Sunday 23:10 UTC.
const a=(id,starts_at,status='confirmed')=>({id,starts_at,status,student_id:id});
test('groups by school-local calendar day, preserves chronological upcoming order, and closes declined/cancelled future rows',()=>{
 const rows=[a('future2','2026-04-04T10:00:00Z'),a('todayLate','2026-03-30T12:15:00Z'),a('past','2026-03-29T12:00:00Z'),
  a('future1','2026-04-01T10:00:00Z'),a('closed','2026-04-02T10:00:00Z','cancelled'),a('malformed','impossible'),
  a('todayEarly','2026-03-29T23:03:00Z','requested')];
 const {today,upcoming,past,timeZone,source}=groupFamilyAppointments(rows,{now:date,timeZone:'Europe/London'});
 assert.deepEqual(today.map(x=>x.row.id),['todayEarly','todayLate']);
 assert.deepEqual(upcoming.map(x=>x.row.id),['future1','future2']);
 assert.deepEqual(past.map(x=>x.row.id),['closed','past']);
 assert.equal(today[0].actionable,false);assert.equal(today[1].actionable,true);
 assert.equal(timeZone,'Europe/London');assert.equal(source,'school');
});
test('same-day does not imply In progress; expired requests and closed rows never invoke mutation-form callback',()=>{
 const rows=[a('old','2026-03-29T23:03:00Z','requested'),a('good','2026-03-30T12:15:00Z'),a('closed','2026-03-30T15:00:00Z','declined')],ids=[];
 const html=renderFamilyServices({appointments:rows,viewMeeting:true,now:date,timeZone:'Europe/London',meetingActions:r=>{
  ids.push(r.id);return '<form data-family="meetingCancel"></form>';
 }});
 assert.deepEqual(ids,['good']);assert.match(html,/Not confirmed/);assert.match(html,/School time · Europe\/London/);
 assert.match(html,/Today/);assert.match(html,/Upcoming/);assert.match(html,/Past &amp; closed/);
 assert.doesNotMatch(html,/In progress|Happening now/i);assert.match(html,/data-family="meetingCancel"/);
});
test('escapes user and server display text, keeps trusted action templates, and keeps support-only roles free of appointment UI',()=>{
 const unsafe='<script>alert(1)</script>',students=new Map([['child',unsafe]]);
 const html=renderFamilyServices({appointments:[a('child','2026-04-01T12:00:00Z')],students,tickets:[{
  subject:unsafe,category:'feedback',status:'open',created_at:'2026-03-29T08:00:00Z'
 }],viewMeeting:true,now:date,deviceTimeZone:'UTC',
 meetingForm:'<form data-family="meetingRequest"></form>',ticketForm:'<form data-family="ticketOpen"></form>',
 ticketActions:()=>'<form data-family="ticketResolve"></form>'});
 assert.doesNotMatch(html,/<script>/);assert.equal(html.split('&lt;script&gt;').length-1,2);
 for(const tag of ['meetingRequest','ticketOpen','ticketResolve'])assert.ok(html.includes('data-family="'+tag+'"'));
 const support=renderFamilyServices({viewMeeting:false,appointments:[a('child','2026-04-01T12:00:00Z')],students,now:date,deviceTimeZone:'UTC'});
 assert.match(support,/Support &amp; feedback/);assert.match(support,/Device time · UTC/);assert.doesNotMatch(support,/Parent–teacher meetings|alert\(1\)/);
});
test('stylesheet is allowlisted and mounted once; invalid school timezone explicitly falls back to device time',()=>{
 const nodes=[];
 const doc={head:{append:x=>nodes.push(x)},querySelector:()=>nodes[0],createElement:()=>({dataset:{}})};
 attachFamilyServicesStyles(doc);attachFamilyServicesStyles(doc);
 assert.equal(nodes.length,1);assert.equal(nodes[0].href,'./school-family-services.css?v=1');
 const x=groupFamilyAppointments([],{now:date,timeZone:'Invalid/Local',deviceTimeZone:'UTC'});
 assert.equal(x.timeZone,'UTC');assert.equal(x.source,'device');
});
