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
test('maps bank-specific headers, ignores debits and keeps names local',()=>{
 const csv='Customer;Memo;Deposit;Bank ID;Side\nIbrahim;'+ref+';2,500.00; 00041 ;CR\nOther;'+ref+';42;00042;DR';
 const m={reference:'Memo',amount:'Deposit',transaction:'Bank ID',name:'Customer',direction:'Side',creditValue:'CR',fixedCurrency:'PKR',delimiter:'semicolon'};
 const rows=statementRows(csv,m);
 assert.deepEqual(rows.map(r=>[r.reference,r.amount,r.currency,r.transaction,r.name,r.debit]),[[ref,'2500.00','PKR','00041','Ibrahim',false],[ref,'42','PKR','00042','Other',true]]);
});
test('a configured column must exist and cannot fill two roles',()=>{
 assert.throws(()=>statementRows('Memo,Amount\n'+ref+',100',{reference:'Memo',amount:'Amount',transaction:'Memo',fixedCurrency:'PKR'}),/distinct/);
 assert.throws(()=>statementRows('Memo,Amount\n'+ref+',100',{reference:'Memo',amount:'Amount',transaction:'Bank ID',fixedCurrency:'PKR'}),/Bank ID/);
});
