import { test } from 'node:test';
import assert from 'node:assert/strict';
import { branchQuery, renderBranchOverview, scopedPages } from '../school-branch-scope.mjs';
test('branch list and transitive class and student reads get explicit filters',()=>{
 const id='branch-a';
 const q=()=>new URLSearchParams({select:'id,name'});
 assert.equal(branchQuery('school_branches',q(),id).get('id'),'eq.branch-a');
 assert.equal(branchQuery('school_admissions',q(),id).get('branch_id'),'eq.branch-a');
 const lessons=branchQuery('school_lessons',q(),id);
 assert.match(lessons.get('select'),/school_classes!inner/);
 assert.equal(lessons.get('branch_scope.branch_id'),'eq.branch-a');
 const attend=branchQuery('school_attendance',q(),id);
 assert.equal(attend.get('branch_scope.school_classes.branch_id'),'eq.branch-a');
 assert.equal(scopedPages.has('Payroll'),false);
 assert.equal(scopedPages.has('Library'),false);
});
test('branch summary distinguishes unmarked days and escapes all record text',()=>{
 const html=renderBranchOverview({branch_name:'A < Campus',classes:1,students:2,today:{date:'2026-12-16',present:0,absent:1,unmarked:1},week:[{date:'2026-12-15',absent:null},{date:'2026-12-16',absent:1}],absent:[{display_name:'A < B',student_number:'S-001',class_name:'Room C'}]});
 assert.match(html,/A &lt; Campus/);
 assert.match(html,/Not marked/);
 assert.match(html,/Absent 1/);
 assert.match(html,/A &lt; B/);
 assert.doesNotMatch(html,/A < B/);
});
