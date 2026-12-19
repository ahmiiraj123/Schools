import test from 'node:test';
import assert from 'node:assert/strict';
import {jobPdfBase64} from '../school-job-verified-details.mjs';

test('only bounded PDFs with header and EOF pass the applicant upload guard',async()=>{
 const pdf=new Blob(['%PDF-1.7\n%%EOF'],{type:'application/pdf'});
 assert.equal(Buffer.from(await jobPdfBase64(pdf),'base64').toString(),'%PDF-1.7\n%%EOF');
 assert.equal(await jobPdfBase64(null),null);
 for(const file of [new Blob(['%PDF-1.7 with no EOF'],{type:'application/pdf'}),
  new Blob(['This is not a PDF'],{type:'application/pdf'}),
  new Blob(['%PDF-1.7\n%%EOF'],{type:'text/html'}),
  new Blob(['%PDF-1.7\n','A'.repeat(2*1024*1024),'%%EOF'],{type:'application/pdf'})]){
  await assert.rejects(jobPdfBase64(file),/PDF/);
 }
});
