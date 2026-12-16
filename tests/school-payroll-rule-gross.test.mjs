import test from 'node:test';
import assert from 'node:assert/strict';
import {payrollRuleGross} from '../school-payroll.mjs';
test('a draft payroll line can use integer payable days or periods without currency conversion',()=>{
 assert.equal(payrollRuleGross(25000,'6'),150000);
 assert.equal(payrollRuleGross(25000,'0'),0);
 for(const units of ['','-1','5.5','1e2','NaN'])assert.equal(payrollRuleGross(25000,units),null);
 assert.equal(payrollRuleGross(0,'6'),null);
 assert.equal(payrollRuleGross(1e12,'2'),null);
});
