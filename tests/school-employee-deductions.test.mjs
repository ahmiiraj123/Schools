import {test} from 'node:test';
import assert from 'node:assert/strict';
import {attendanceDeductionPayload,attendanceDeductionText} from '../school-employee-deductions.mjs';
const selected={employee_id:'10000000-0000-0000-0000-000000000001',work_date:'2026-12-19',status:'present',updated_at:null};
test('converts money exactly to minor units and keeps both revision guards',()=>{
 const form={amount:'25.10',reason:'Attendance adjustment'},r={currency:'PKR',minor_digits:2,max_minor:10000,revision:null,status:'present',can_edit:true};
 assert.deepEqual(attendanceDeductionPayload(selected,r,form),{employee_id:selected.employee_id,work_date:selected.work_date,attendance_revision:null,revision:null,currency:'PKR',amount_minor:2510,reason:'Attendance adjustment'});
 const rr={...r,currency:'JPY',minor_digits:0};
 assert.equal(attendanceDeductionPayload(selected,rr,{...form,amount:'123'}).amount_minor,123);
});
test('rejects invalid amount, missing reason, non-Present and over-cap edits',()=>{
 const r={currency:'PKR',minor_digits:2,max_minor:10000,status:'present',can_edit:true};
 for(const n of ['0','-1','1e3','1.235','100.01',''])assert.throws(()=>attendanceDeductionPayload(selected,r,{amount:n,reason:'Valid'}));
 assert.throws(()=>attendanceDeductionPayload(selected,r,{amount:'10',reason:' '}));
 assert.throws(()=>attendanceDeductionPayload({...selected,status:'absent'},r,{amount:'1',reason:'Valid'}));
 assert.throws(()=>attendanceDeductionPayload(selected,{...r,can_edit:false},{amount:'1',reason:'Valid'}));
});
test('the server determines cap for a newly staged Present mark, not the previous absent row',()=>{
 const r={currency:'PKR',minor_digits:2,max_minor:0,status:'absent',can_edit:true};
 assert.equal(attendanceDeductionPayload(selected,r,{amount:'15',reason:'Valid'}).amount_minor,1500);
 assert.throws(()=>attendanceDeductionPayload(selected,{...r,status:'present'},{amount:'15',reason:'Valid'}));
 assert.equal(attendanceDeductionText(1500,'PKR',2).includes('15'),true);
});
