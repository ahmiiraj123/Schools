import test from 'node:test';
import assert from 'node:assert/strict';
import {monthDays,dayEvents,monthWindow} from '../school-calendar-month.mjs';

test('month cells align Monday-first and February length follows leap years',()=>{
 const days=monthDays(new Date(2028,1,1));
 assert.equal(days[0],null);
 assert.equal(days[1].getDate(),1);
 assert.equal(days.filter(Boolean).length,29);
 assert.equal(days.length%7,0);
 assert.equal(monthWindow(new Date(2026,11,1)).end.getFullYear(),2027);
});
test('overlap includes multiday events but not an event ending at local midnight',()=>{
 const day=new Date(2026,10,3), t=(d,h=0)=>new Date(2026,10,d,h).toISOString();
 const rows=[{id:1,starts_at:t(2,10),ends_at:t(3,0)},{id:2,starts_at:t(2,10),ends_at:t(3,10)},{id:3,starts_at:t(3,11),ends_at:t(4,11)},{id:4,starts_at:t(4),ends_at:t(5)}];
 assert.deepEqual(dayEvents(rows,day).map(r=>r.id),[2,3]);
});
