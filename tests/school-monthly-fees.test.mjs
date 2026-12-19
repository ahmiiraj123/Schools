import test from 'node:test';
import assert from 'node:assert/strict';
import {moneyMinor,monthlyFeeRows,classRateMarkup,monthlyClassRollup,loadMonthlyClassRollup} from '../school-monthly-fees.mjs';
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
test('the class fee editor takes one amount and no billing month or confirmation field',()=>{
 const html=classRateMarkup({amountMinor:125000,currency:'PKR'});
 assert.match(html,/Monthly class fee/);
 assert.match(html,/value="1250.00"/);
 assert.match(html,/Save fee/);
 assert.doesNotMatch(html,/type="month"|type="checkbox"|Start month/);
});

const bill=(id,student,cls,due,paid,currency='GBP',digits=2)=>({id,student_id:student,billed_class_id:cls,class_name:'Class '+cls,billing_month:'2027-01-01',outstanding_minor:due,paid_minor:paid,currency,minor_digits:digits});
test('class report counts each billed pupil once and keeps mixed currency balances separate',()=>{
 const groups=monthlyClassRollup([bill('1','a','1',450,50),bill('2','a','1',1000,0,'JPY',0),bill('3','b','1',0,600),bill('4','c','1',700,0),bill('5','a','2',550,0)]);
 assert.deepEqual(groups[0],{id:'1',name:'Class 1',billed:3,paid:1,partPaid:1,unpaid:1,outstanding:[{code:'GBP',digits:2,minor:1150},{code:'JPY',digits:0,minor:1000}]});
 assert.equal(groups[1].unpaid,1);
});
test('class report reads all pages before returning totals and refuses partial or drifting totals',async()=>{
 const rows=Array.from({length:51},(_,i)=>bill('invoice'+i,'student'+i,'1',1,0));
 const offsets=[];
 const result=await loadMonthlyClassRollup(async(month,status,offset)=>{assert.equal(month,'2027-01-01');assert.equal(status,'all');offsets.push(offset);return rows.slice(offset,offset+51);},'2027-01-01');
 assert.equal(result[0].unpaid,51);assert.deepEqual(offsets,[0,50]);
 await assert.rejects(loadMonthlyClassRollup(async()=>rows,'2027-01-01',()=>true,1),/exceeds/);
 await assert.rejects(loadMonthlyClassRollup(async()=>rows,'2027-01-01'),/changed during paging/);
 assert.equal(await loadMonthlyClassRollup(async()=>{throw Error('stale load should not execute');},'2027-01-01',()=>false),null);
});


test('monthly student card always has its invoice, but payment options only when a balance is due',async()=>{
 const {studentMonthlyFeeMarkup}=await import('../school-monthly-fees.mjs');
 const row={id:'test',billing_month:'2026-12-01',currency:'GBP',minor_digits:2,amount_minor:1000};
 for(const [state,outstanding_minor,expected] of [['paid',0,false],['paid',20,false],['part-paid',300,true],['unpaid',1000,true],['unpaid',null,false]]){
  const markup=studentMonthlyFeeMarkup([{...row,state,outstanding_minor}]);
  assert.match(markup,/View invoice/);
  assert.equal(markup.includes('data-monthly-payment='),expected);
  assert.doesNotMatch(markup,/Invoice \/ payment options|<details>/);
 }
});

test('student total due combines all valid balances but never combines currencies',async()=>{
 const {studentTotalDueMarkup}=await import('../school-monthly-fees.mjs');
 const line=(currency,n)=>({currency,minor_digits:2,outstanding_minor:n});
 const markup=studentTotalDueMarkup([line('GBP',200),line('GBP',300),line('PKR',100000),line('GBP',0)]);
 assert.match(markup,/Total due/i);
 assert.match(markup,/£5\.00/);
 assert.match(markup,/1,000/);
 assert.doesNotMatch(markup,/£1,005/);
});
