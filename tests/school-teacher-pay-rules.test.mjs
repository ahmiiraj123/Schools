import test from 'node:test';
import assert from 'node:assert/strict';
import {mountTeacherPayRules,validateTeacherPayRule} from '../school-teacher-pay-rules.mjs';

const doc={createElement:tag=>{
 const v={tag,children:[],ownerDocument:doc,textContent:'',value:'',disabled:false,
  append(...nodes){this.children.push(...nodes)},replaceChildren(...nodes){this.children=nodes},
  setAttribute(k,x){this[k]=x},addEventListener(k,callback){this[k]=callback},
  contains(n){return this===n||this.children.some(c=>c.contains?.(n))}
 };
 return v;
}};
function find(n,p){return p(n)?n:n.children?.map(c=>find(c,p)).find(Boolean);}
const schoolId='10000000-0000-0000-0000-000000000001',teacherId='10000000-0000-0000-0000-000000000002';
test('teacher pay amounts use exact currency minor units and only supported pay bases',()=>{
 assert.deepEqual(validateTeacherPayRule('per_period','12.345','KWD'),{p_basis:'per_period',p_rate_minor:12345,p_currency:'KWD'});
 assert.deepEqual(validateTeacherPayRule('per_day','2500','jpy'),{p_basis:'per_day',p_rate_minor:2500,p_currency:'JPY'});
 assert.ok(validateTeacherPayRule('per_day','2500.1','JPY').error);
 assert.ok(validateTeacherPayRule('per_day','0','GBP').error);
 assert.ok(validateTeacherPayRule('per_day','5','ZZZ').error);
 assert.deepEqual(validateTeacherPayRule('monthly','40000','PKR'),{p_basis:'monthly',p_rate_minor:4000000,p_currency:'PKR'});
 assert.deepEqual(validateTeacherPayRule('per_hour','100','PKR'),{p_basis:'per_hour',p_rate_minor:10000,p_currency:'PKR'});
 assert.ok(validateTeacherPayRule('both','500','PKR').error);
});
test('an unconfigured teacher has no default basis/rate; edits save only that teacher and result refreshes the summary',async()=>{
 const root=doc.createElement('main'),calls=[];
 await mountTeacherPayRules(root,{schoolId,teacherId,rpc:async (route,payload)=>{
  calls.push({route,payload});
  return route==='schools_teacher_pay_rule'?{configured:false,school_currency:'PKR'}:
   {configured:true,basis:payload.p_basis,rate_minor:payload.p_rate_minor,currency:payload.p_currency,minor_digits:2,school_currency:'PKR'};
 }});
 const byName=name=>find(root,n=>n.name===name);
 assert.deepEqual(calls,[{route:'schools_teacher_pay_rule',payload:{p_school_id:schoolId,p_teacher_id:teacherId}}]);
 assert.equal(byName('pay_basis').value,'');assert.equal(byName('rate').value,'');assert.equal(byName('currency').value,'PKR');
 byName('pay_basis').value='per_period';byName('rate').value='135.50';
 await find(root,n=>n.tag==='form').submit({preventDefault(){}});
 assert.deepEqual(calls[1],{route:'schools_save_teacher_pay_rule',payload:{p_school_id:schoolId,p_teacher_id:teacherId,p_basis:'per_period',p_rate_minor:13550,p_currency:'PKR'}});
 assert.ok(find(root,n=>n.textContent.includes('per period')));
 assert.ok(find(root,n=>n.textContent==='Salary saved.'));
});
test('payroll picker does not read a pay rate until a teacher is selected, and load errors never expose editable fields',async()=>{
 const root=doc.createElement('main'),calls=[];
 await mountTeacherPayRules(root,{schoolId,rpc:async (route,payload)=>{
  calls.push({route,payload});if(route==='schools_teacher_pay_rule_options')return [{user_id:teacherId,display_name:'A teacher'}];
  throw Error('Denied');
 }});
 assert.deepEqual(calls.map(x=>x.route),['schools_teacher_pay_rule_options']);
 const teacher=find(root,n=>n.name==='teacher_id');teacher.value=teacherId;
 await teacher.change();
 assert.deepEqual(calls.map(x=>x.route),['schools_teacher_pay_rule_options','schools_teacher_pay_rule']);
 assert.ok(!find(root,n=>n.name==='rate'));
 assert.ok(find(root,n=>n.textContent==='Could not load this teacher’s pay rule.'));
});
