import assert from 'node:assert/strict';
import test from 'node:test';
import {resultToken,publicResultProof,privateResultProofLink,samePublishedMarks} from '../school-result-verifier.mjs';
const token='a'.repeat(64);
test('accepts only a single exact opaque proof token',()=>{
 assert.equal(resultToken('#result-proof='+token),token);
 assert.equal(resultToken('#result-proof='+token+'&other=1'),null);
 assert.equal(resultToken('#result-proof='+token+'&result-proof='+token),null);
 assert.equal(resultToken('#result-proof=bad'),null);
 assert.equal(privateResultProofLink(token),'/app#result-proof='+token);
});
test('public verification output excludes the pupil and marks even when supplied by a faulty API',()=>{
 const found=publicResultProof({verified:true,school_name:'School',exam_name:'Final',reference:'ABCD1234',issued_at:'2026-12-19T00:00:00Z',student_name:'Student',marks:[80]});
 assert.deepEqual(found,{school:'School',exam:'Final',reference:'ABCD1234',issuedAt:'2026-12-19T00:00:00Z'});
 assert.equal(publicResultProof({verified:false}),null);
});

test('the printed PDF must match the current verified server scores, including repeats',()=>{
 const pdf=[{subject:'Maths',score:70},{subject:'English',score:null},{subject:'Maths',score:'85'}];
 assert.equal(samePublishedMarks(pdf,[{subject:'Maths',score_percent:85},{subject:'Maths',score_percent:70}]),true);
 assert.equal(samePublishedMarks(pdf,[{subject:'Maths',score_percent:86},{subject:'Maths',score_percent:70}]),false);
 assert.equal(samePublishedMarks(pdf,[{subject:'Maths',score_percent:70}]),false);
});

test('an explicitly shared and unexpired card exposes only subject scores for direct comparison',()=>{
 const data={verified:true,school_name:'School',exam_name:'Final',reference:'ABCD1234',issued_at:'2026-12-19T00:00:00Z',
   marks_shared_until:'2027-01-18T00:00:00Z',student_name:'Hidden',student_id:'Hidden',
   subjects:[{subject:'Maths',score_percent:'82.25',teacher:'Private'},{subject:'English',score_percent:71},{subject:'Outlier',score_percent:150}]};
 assert.deepEqual(publicResultProof(data,'2026-12-20T00:00:00Z').subjects,[{subject:'Maths',score_percent:82.25},{subject:'English',score_percent:71}]);
 assert.equal(publicResultProof(data,'2027-01-19T00:00:00Z').subjects,undefined);
 assert.equal(publicResultProof({...data,marks_shared_until:null},'2026-12-20T00:00:00Z').subjects,undefined);
});
test('verification formats the school release date and never the QR creation date',async()=>{
 const {resultReleaseLabel}=await import('../school-result-verifier.mjs');
 const result=publicResultProof({verified:true,school_name:'Demo School',exam_name:'Final',reference:'FIXTURE',
  issued_at:'2026-12-19T03:00:00Z',result_released_on:'2026-12-16'});
 assert.equal(resultReleaseLabel(result.resultReleasedOn),'16 Dec 2026');
 assert.equal(resultReleaseLabel('2026-02-30'),'Not available');
 assert.equal(resultReleaseLabel(null),'Not available');
});
test('explicit indefinite sharing includes marks without any expiry date',()=>{
 const proof=publicResultProof({verified:true,school_name:'School',exam_name:'Final',reference:'FIXTURE',
  issued_at:'2026-12-19T03:00:00Z',result_released_on:'2026-12-16',marks_access:'link',
  subjects:[{subject:'Maths',score_percent:88}],student_name:'must not show'},'2126-12-20T00:00:00Z');
 assert.deepEqual(proof.subjects,[{subject:'Maths',score_percent:88}]);
 assert.equal(proof.student_name,undefined);
});
test('student sees distinct shareable and private PDF buttons instead of a browser confirmation',async()=>{
 const {examListMarkup}=await import('../school-exams.mjs');
 const exam=[{id:'exam',name:'Final',class_name:'Grade',papers:[{published:true}]}];
 const html=examListMarkup(exam,{view:'results',student:true});
 assert.match(html,/Download shareable PDF/);assert.match(html,/Download private copy/);assert.match(html,/Anyone with the QR/);
 assert.doesNotMatch(examListMarkup(exam,{view:'results',student:false}),/shareable PDF/);
});
