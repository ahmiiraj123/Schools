import test from 'node:test';
import assert from 'node:assert/strict';
import {assignmentGradingRule,assignmentScore} from '../school-assignment-gradebook.mjs';
test('assignment scoring rules accept decimal marks while blocking passing values above total',()=>{
 assert.deepEqual(assignmentGradingRule('20','10.5'),{total:20,passing:10.5});
 for(const rule of [['20','21'],['','10'],['20',''],['0','0'],['1e2','10'],['10001','1'],['20','10.567']])assert.equal(assignmentGradingRule(...rule),null);
 assert.equal(assignmentScore('0',20),0);assert.equal(assignmentScore('10.5',20),10.5);
 assert.equal(assignmentScore('',20),null);assert.equal(assignmentScore('20.01',20),null);
});

test('gradebook records marks and shows the server result without guessing missing grades',async()=>{
 const {mountAssignmentGradebook}=await import('../school-assignment-gradebook.mjs');
 const doc={createElement(tag){return {tag,ownerDocument:doc,kids:[],events:{},isConnected:true,
  setAttribute(){},append(...nodes){this.kids.push(...nodes);},replaceChildren(...nodes){this.kids=nodes;},addEventListener(e,f){this.events[e]=f;}};}};
 function find(node,pick){if(pick(node))return node;for(const n of node.kids){const match=find(n,pick);if(match)return match;}}
 const root=doc.createElement('main'),requests=[];
 await mountAssignmentGradebook(root,{call:async (action,body)=>{
  requests.push([action,body]);return action==='read'?{total:20,passing:10,can_grade:true,rows:[{student_id:'p',student_name:'Synthetic pupil',editable:true,score:null,status:'ungraded'}]}:{total:20,passing:10,score:10,status:'pass'};
 }});
 assert.ok(find(root,x=>x.textContent==='Not graded'));
 const input=find(root,x=>x.tag==='input'),form=find(root,x=>x.tag==='form');
 input.value='21';await form.events.submit({preventDefault(){}});assert.equal(requests.length,1);
 input.value='10';await form.events.submit({preventDefault(){}});
 assert.deepEqual(requests.at(-1),['save',{p_student_id:'p',p_score:10}]);
 assert.ok(find(root,x=>x.textContent==='10 / 20 · Pass'));
});
