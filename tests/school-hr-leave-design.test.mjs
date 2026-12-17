import test from 'node:test';
import assert from 'node:assert/strict';
import {filterStaffLeave,staffLeaveCounts} from '../school-hr-leave.mjs';
const requests=[
 {id:'own',employee_id:'a',category:'annual',starts_on:'2026-12-08',ends_on:'2026-12-11'},
 {id:'different',employee_id:'b',category:'personal',starts_on:'2026-12-12',ends_on:'2026-12-12'},
 {id:'upcoming',employee_id:'b',category:'annual',starts_on:'2026-12-31',ends_on:'2027-01-03'}
];
const decisions=new Map([['different','rejected'],['upcoming','approved']]);
test('leave filters intersect and include requests which overlap the chosen period',()=>{
 assert.deepEqual(filterStaffLeave(requests,decisions,{user:'a',category:'annual',status:'pending',from:'2026-12-10',to:'2026-12-10'}).map(x=>x.id),['own']);
 assert.deepEqual(filterStaffLeave(requests,decisions,{status:'approved',from:'2027-01-01',to:'2027-01-02'}).map(x=>x.id),['upcoming']);
 assert.deepEqual(filterStaffLeave(requests,decisions,{category:'personal',status:'pending'}),[]);
});
test('counts reflect only the loaded records in the selected scope',()=>{
 assert.deepEqual(staffLeaveCounts(requests,decisions),{pending:1,approved:1,rejected:1});
 assert.deepEqual(staffLeaveCounts(filterStaffLeave(requests,decisions,{user:'a'}),decisions),{pending:1,approved:0,rejected:0});
});
