import test from 'node:test';
import assert from 'node:assert/strict';
import {guardianClassSelection,mountGuardianClasses} from '../school-guardian-classes.mjs';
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

const pickBy=(page,name)=>page.all.find(n=>n.className===name);
class Node {
 constructor(tag,doc){this.tag=tag;this.ownerDocument=doc;this.nodes=[];this.textContent='';}
 append(...nodes){this.nodes.push(...nodes);}
 replaceChildren(...nodes){this.nodes=nodes;this.textContent='';}
 setAttribute(k,v){this[k]=v;}
 get all(){return [this,...this.nodes.flatMap(n=>n.all)];}
 get copy(){return this.all.map(n=>n.textContent).join(' ');}
}
const doc={createElement:tag=>new Node(tag,doc)};
const sample={...a,subject_details:[
 {name:'Maths',teacher_names:['Teacher Name','Teacher Name','masked@example.invalid'],phone:'private-contact'},
 {name:'Art',teacher_names:[]},
]};
test('parent view mirrors Student My Class panels and shows only valid assigned teacher names',async()=>{
 const page=doc.createElement('main');
 await mountGuardianClasses(page,{current:()=>true,read:async()=>[sample]});
 assert.ok(pickBy(page,'myclass-hero'));
 assert.ok(pickBy(page,'myclass-subjects'));
 assert.match(page.copy,/Subjects & teachers/);
 assert.match(page.copy,/Teacher Name/);
 assert.match(page.copy,/Art Teacher not assigned/);
 assert.doesNotMatch(page.copy,/masked@|private-contact|Class Participants/);
 assert.equal(page.all.filter(n=>n.textContent==='Teacher Name').length,1);
 assert.equal(page.all.some(n=>n.tag==='select'),false);
});
test('verified class selector works and clears on invented selection',async()=>{
 const page=doc.createElement('main');
 await mountGuardianClasses(page,{current:()=>true,read:async()=>[sample,b]});
 const filter=page.all.find(n=>n.tag==='select');
 assert.doesNotMatch(page.copy,/Teacher Name/);
 filter.value=sample.id; filter.onchange();
 assert.match(page.copy,/Teacher Name/);
 filter.value='invalid'; filter.onchange();
 assert.doesNotMatch(page.copy,/Teacher Name/);
});
test('missing new metadata falls back to subject names without inventing a teacher',async()=>{
 const page=doc.createElement('main');
 await mountGuardianClasses(page,{current:()=>true,read:async()=>[a]});
 assert.match(page.copy,/Maths Teacher not assigned/);
});

test('quiet refresh preserves selection and DOM on unchanged data and clears revoked access',async()=>{
 const page=doc.createElement('main');
 let roster=[sample,b],revoked=false;
 const view=await mountGuardianClasses(page,{current:()=>true,read:async()=>{
  if(revoked)throw {code:'42501'};return roster;
 }});
 const first=page.all.find(n=>n.tag==='select');
 first.value=sample.id;first.onchange();
 await view.refresh();
 assert.equal(first,page.all.find(n=>n.tag==='select'));
 roster=[{...sample,subject_details:[{name:'Maths',teacher_names:['New Teacher']}]},b];
 await view.refresh(roster);
 assert.equal(page.all.find(n=>n.tag==='select').value,sample.id);
 assert.match(page.copy,/New Teacher/);
 assert.doesNotMatch(page.copy,/Teacher Name/);
 revoked=true;await view.refresh();
 assert.doesNotMatch(page.copy,/New Teacher|Linked A/);
 assert.match(page.copy,/Linked class access changed/);
});
