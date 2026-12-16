import test from 'node:test';
import assert from 'node:assert/strict';
import {statementRows, matchStatement} from '../school-bank-match.mjs';
const ref='SCH000000000000002', h='reference,amount,currency\r\n';
test('statement uses exact currency and decimal amount; duplicate credits require review',()=>{
 const rows=statementRows(h+`"Paid ${ref}, branch",2500.00,PKR\r\n${ref},100,PKR\r\n${ref},100,PKR\r\n${ref},15,GBP\r\n`);
 const out=matchStatement(rows,[{reference:ref,currency:'PKR',minor_digits:2,outstanding_minor:250000}]);
 assert.deepEqual(out.map(r=>r.status),['Full balance','Possible duplicate','Possible duplicate','Currency mismatch']);
});
test('unmatched, partial, overpayments, zero and excessive precision are not mistaken for full payments',()=>{
 const rows=statementRows(h+`unknown,999,PKR\n${ref},20,PKR\n${ref},30,PKR\n${ref},0,PKR\n${ref},0.001,PKR\n`);
 assert.deepEqual(matchStatement(rows,[{reference:ref,currency:'PKR',minor_digits:2,outstanding_minor:2500}]).map(r=>r.status),
  ['No challan reference','Part payment','Exceeds balance','Invalid credit amount','Invalid credit amount']);
});
test('rejects bad headers and malformed file rather than interpreting it as a credit list',()=>{
 assert.throws(()=>statementRows('amount,currency\n2,PKR'),/columns/);
 assert.throws(()=>statementRows(h+'"unclosed,2,PKR'),/CSV/);
});
