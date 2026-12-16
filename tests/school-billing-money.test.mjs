import test from 'node:test';
import assert from 'node:assert/strict';
import {chargeUnits,formatBillingMoney,bankPreset} from '../school-billing-money.mjs';
test('handles zero, two, three decimal currencies and old invoice scales',()=>{
 assert.equal(chargeUnits('2500','JPY'),2500);
 assert.equal(chargeUnits('12.34','PKR'),1234);
 assert.equal(chargeUnits('1.234','KWD'),1234);
 assert.equal(chargeUnits('1.23','JPY'),null);
 assert.equal(chargeUnits('1.234','USD'),null);
 assert.match(formatBillingMoney(1234,'KWD',3),/1\.234/);
 assert.match(formatBillingMoney(250000,'JPY',2),/2,500/);
});
test('country presets offer distinct labels and a generic fallback',()=>{
 assert.equal(bankPreset('PK').title,'Bank fee challan');
 assert.equal(bankPreset('GB').routing,'Sort code');
 assert.equal(bankPreset('US').routing,'ACH routing number');
 assert.equal(bankPreset('KE').routing,'Routing / branch code');
});
