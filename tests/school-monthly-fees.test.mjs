import test from 'node:test';
import assert from 'node:assert/strict';
import {moneyMinor,monthlyFeeRows} from '../school-monthly-fees.mjs';
test('fee amounts are converted exactly and extras cannot be zero',()=>{
 assert.equal(moneyMinor('50.09'),5009);
 assert.equal(moneyMinor('0'),null);
 assert.equal(moneyMinor('0',true),0);
 assert.equal(moneyMinor('1.001'),null);
});
test('monthly histories show payment methods and escaped charges',()=>{
 const html=monthlyFeeRows([{id:'x',student_name:'A',currency:'GBP',billing_month:'2027-01-01',state:'part-paid',amount_minor:5500,tuition_minor:5000,outstanding_minor:3000,payments:[{amount_minor:2500,method:'bank_transfer'}],additions:[{label:'<Fine>',kind:'fine',amount_minor:500}]}]);
 assert.match(html,/2027-01/);assert.match(html,/Part-paid/);assert.match(html,/Bank transfer/);
 assert.match(html,/&lt;Fine&gt;/);assert.doesNotMatch(html,/<Fine>/);
});
