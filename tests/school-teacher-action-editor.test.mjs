import test from 'node:test';
import assert from 'node:assert/strict';
import {normalizeTeacherActions} from '../school-teacher-action-editor.mjs';
test('only valid registered action metadata reaches the owner; new keys appear without frontend changes',()=>{
 const a={key:'create_paper',label:'Create Paper',description:'Own drafts only',allowed:false};
 const b={key:'future_group',label:'Future school action',description:'New capability',allowed:true};
 assert.deepEqual(normalizeTeacherActions({actions:[a,b]}),[a,b]);
 assert.equal(normalizeTeacherActions({actions:[a,a]}),null);
 assert.equal(normalizeTeacherActions({actions:[{...a,allowed:'yes'}]}),null);
 assert.equal(normalizeTeacherActions({actions:[{...a,key:'__proto__'}]}),null);
 assert.deepEqual(normalizeTeacherActions({actions:[]}),[]);
});
