import test from 'node:test';
import assert from 'node:assert/strict';
import {prepareStaffTimeRows} from '../school-staff-time-import.mjs';
const opts={delimiter:'semicolon',staff:'Account',start:'In',end:'Out'};
test('normalizes a mapped offset CSV while retaining row ordering',()=>{
 const [{input,error}]=prepareStaffTimeRows('Out;Account;In\n2026-01-01T14:00:00+05:00;teacher@example.test;2026-01-01T10:00:00+05:00',opts);
 assert.equal(error,undefined);
 assert.deepEqual(input,{row:1,staff:'teacher@example.test',start:'2026-01-01T05:00:00.000Z',end:'2026-01-01T09:00:00.000Z'});
});
test('rejects ambiguous local timestamps and normalized invalid dates',()=>{
 const rows=prepareStaffTimeRows('Account;In;Out\na@example.test;2026-01-01T09:00;2026-01-01T10:00Z\na@example.test;2026-02-30T09:00Z;2026-03-03T10:00Z',opts);
 assert.ok(rows.every(x=>x.error&&!x.input));
});
test('rejects repeated mapping of headers and unknown columns',()=>{
 const file='Out;Account;In\nend;person;start';
 assert.throws(()=>prepareStaffTimeRows(file,{...opts,start:'Out'}),/distinct/);
 assert.throws(()=>prepareStaffTimeRows(file,{...opts,end:'Finish'}),/Finish/);
});
