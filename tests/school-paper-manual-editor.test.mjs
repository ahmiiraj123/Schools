import test from 'node:test';
import assert from 'node:assert/strict';
import {adjustManualText,toggleManualMark} from '../school-paper-manual-editor.mjs';
test('formatting partially overlapping ranges merges and later splits exactly',()=>{
 const draft={text:'abcdefgh',marks:[]};
 assert.ok(toggleManualMark(draft,'bold',1,4));assert.ok(toggleManualMark(draft,'bold',3,6));
 assert.deepEqual(draft.marks,[{start:1,end:6,style:'bold'}]);
 assert.ok(toggleManualMark(draft,'bold',2,4));
 assert.deepEqual(draft.marks,[{start:1,end:2,style:'bold'},{start:4,end:6,style:'bold'}]);
});
test('turning off a selection in stored whole-block formatting keeps outside text bold',()=>{
 const draft={text:'abcdef',bold:true,marks:[{start:1,end:2,style:'italic'}]};
 assert.ok(toggleManualMark(draft,'bold',1,4));
 assert.equal(draft.bold,false);
 assert.deepEqual(draft.marks,[{start:1,end:2,style:'italic'},{start:0,end:1,style:'bold'},{start:4,end:6,style:'bold'}]);
});
test('inline edits preserve formatting outside the changed range',()=>{
 const draft={text:'hello world',marks:[{start:6,end:11,style:'underline'}]};
 adjustManualText(draft,'say hello world');
 assert.deepEqual(draft.marks,[{start:10,end:15,style:'underline'}]);
 adjustManualText(draft,'say hello ');
 assert.deepEqual(draft.marks,[]);
});
