import test from 'node:test';
import assert from 'node:assert/strict';
import {guardianClassSelection} from '../school-guardian-classes.mjs';
const ids=['00000000-0000-4000-8000-000000000005','00000000-0000-4000-8000-000000000007'];
const a={id:ids[0],name:'Grade 6',branch:'Branch A',children:[{name:'Linked A'},{name:'Linked B'}],subjects:['Maths']},b={id:ids[1],name:'Grade 7',children:[{name:'Linked C'}],subjects:[]};
test('only one distinct linked class opens automatically, regardless of child count',()=>{
 assert.equal(guardianClassSelection([a]).selected.id,ids[0]);
 assert.equal(guardianClassSelection([]).selected,null);
 assert.equal(guardianClassSelection([a,b]).selected,null);
});
test('class selection cannot escape the verified payload and discards unrelated fields',()=>{
 assert.equal(guardianClassSelection([a,b],ids[1]).selected.id,ids[1]);
 assert.equal(guardianClassSelection([a,b],'bad').selected,null);
 assert.equal(guardianClassSelection([a,b],'00000000-0000-4000-8000-000000000099').selected,null);
 const safe=guardianClassSelection([{...a,wholeSchool:[1],children:[{name:'Linked A',student_number:'private'}]}]).selected;
 assert.deepEqual(safe.children,[{name:'Linked A'}]);assert.equal(safe.wholeSchool,undefined);
});
