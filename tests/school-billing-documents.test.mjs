import test from 'node:test';
import assert from 'node:assert/strict';
import {invoiceLines} from '../school-billing-documents.mjs';
const data={reference:'SCH0001',country:'PK',currency:'PKR',minor_digits:2,issuer_name:'Fixture School',student_name:'طالب علم',amount_minor:250000,paid_minor:0,outstanding_minor:250000,due_date:'2026-12-31',bank:{country:'PK',account:'PK0001',bank_name:'Fixture Bank'}};
test('invoice and PKR challan use the same reference but only the challan contains bank details',()=>{
 const invoice=invoiceLines(data,false);
 assert.equal(invoice.title,'Fee invoice');
 assert.equal(invoice.lines.find(x=>x[0]==='Student')[1],'طالب علم');
 assert.ok(!invoice.lines.some(x=>x.includes('PK0001')));
 const slip=invoiceLines(data,true);
 assert.equal(slip.title,'Bank fee challan');
 assert.deepEqual(slip.lines.find(x=>x[0]==='Account number or IBAN'),['Account number or IBAN','PK0001']);
 assert.deepEqual(slip.lines[0],['Invoice reference','SCH0001']);
});
