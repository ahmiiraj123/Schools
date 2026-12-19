import {test} from 'node:test';
import assert from 'node:assert/strict';
import {pendingNavigationBadges,paintPendingNavigation} from '../school-pending-badges.mjs';
test('only allowlisted positive badge counts surface on permitted nav entries',()=>{
 const rows=pendingNavigationBadges({admissions:203,students:0,online_admissions:2,recruitment:'9',staff_leave:-1,payroll_credits:1,unknown:50},['Admissions','Payroll','Recruitment']);
 assert.deepEqual(rows,[{panel:'Admissions',count:203,label:'203 pending applications',display:'99+'},{panel:'Payroll',count:1,label:'1 new salary credit',display:'1'}]);
});
test('unavailable counts never overwrite the existing platform Requests badge',()=>{
 const nodes=[{panel:'Admissions',hidden:false,textContent:'old',setAttribute(k,v){this[k]=v},getAttribute(){return this.panel},removeAttribute(k){delete this[k]}},
  {panel:'Payroll',hidden:true,textContent:'',setAttribute(k,v){this[k]=v},getAttribute(){return this.panel},removeAttribute(k){delete this[k]}}];
 const container={querySelectorAll:s=>s==='[data-school-pending-count]'?nodes:[]};
 paintPendingNavigation(container,{payroll_credits:2},['Admissions','Payroll']);
 assert.equal(nodes[0].hidden,true);assert.equal(nodes[1].textContent,'2');assert.equal(nodes[1].title,'2 new salary credits');
 paintPendingNavigation(container,{},['Payroll']);assert.equal(nodes[1].hidden,true);
});
