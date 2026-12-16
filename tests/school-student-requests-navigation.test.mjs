import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
const source=readFileSync(new URL('../workspace.js',import.meta.url),'utf8');
test('Student requests is an authorised dialog launch from Students, not a sidebar route',()=>{
 assert.doesNotMatch(source.match(/const sections=\[[^\n]+/)[0],/'Student requests'/);
 assert.doesNotMatch(source,/if\(name==='Student requests'\)/);
 assert.match(source,/manage\?'<button[^>]+data-open-student-requests>Student requests/);
 assert.match(source,/<dialog id="student-requests-dialog"/);
 assert.match(source,/state.screen==='Students'.*manageStudentProfiles\(\)/);
 assert.match(source,/dialog\.open&&dialog\._studentRequests===marker/);
 assert.match(source,/schools_review_student_access_requests/);
 assert.match(source,/method\+'_scoped'/);
});
