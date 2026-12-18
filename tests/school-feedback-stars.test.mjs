import assert from 'node:assert/strict';
import test from 'node:test';
import {mountLessonFeedback} from '../school-lesson-feedback.mjs';
function node(tag='div'){
 return {tag,children:[],events:{},attrs:{},style:{},className:'',
  ownerDocument:{createElement:node},append(x){this.children.push(x);},replaceChildren(){this.children=[];},
  setAttribute(k,v){this.attrs[k]=v;},addEventListener(k,f){this.events[k]=f;}
 };
}
const all=(n,tag)=>[...(n.tag===tag?[n]:[]),...n.children.flatMap(x=>all(x,tag))];
test('five visible stars per question, accessible radio names, and independent cumulative fills',async()=>{
 const root=node();
 await mountLessonFeedback(root,{call:async()=>[{lesson_id:'lesson',subject_name:'Maths'}]});
 const groups=all(root,'fieldset');assert.equal(groups.length,4);
 const group=groups[0];const radios=all(group,'input'),icons=all(group,'span');
 assert.equal(radios.length,5);
 assert.deepEqual(icons.map(x=>x.textContent),Array(5).fill('☆'));
 assert.deepEqual(radios.map(x=>x.attrs['aria-label']),['1 star','2 stars','3 stars','4 stars','5 stars']);
 radios[2].checked=true;radios[2].events.change();
 assert.deepEqual(icons.map(x=>x.textContent),['★','★','★','☆','☆']);
 radios[2].checked=false;radios[0].checked=true;radios[0].events.change();
 assert.deepEqual(icons.map(x=>x.textContent),['★','☆','☆','☆','☆']);
 assert.deepEqual(all(groups[1],'span').map(x=>x.textContent),Array(5).fill('☆'));
});
