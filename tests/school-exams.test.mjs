import test from 'node:test';
import assert from 'node:assert/strict';
import {examListMarkup} from '../school-exams.mjs';
test('list shows a single class exam for multiple papers and escapes labels',()=>{
 const markup=examListMarkup([{id:'g',name:'<Midterm>',class_name:'Grade 8 A',papers:[{subject:'Maths'},{subject:'English'}]}]);
 assert.equal((markup.match(/Open exam/g)||[]).length,1);
 assert.match(markup,/&lt;Midterm&gt;/);
 assert.match(markup,/Grade 8 A · 2 subjects/);
 assert.doesNotMatch(markup,/<Midterm>/);
 assert.match(examListMarkup([]),/No exams to show/);
});
