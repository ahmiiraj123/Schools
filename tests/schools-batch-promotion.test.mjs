import {test} from 'node:test';
import assert from 'node:assert/strict';
import {openBatchPromotion,selectionIds} from '../school-batch-promotion.mjs';
class El {
 constructor(tag){this.tag=tag;this.children=[];this.listeners={};this.open=false;this.disabled=false;this.value='';this.style={};}
 append(n){n.parent=this;this.children.push(n);}
 remove(){this.parent.children=this.parent.children.filter(n=>n!==this);}
 setAttribute(){}
 showModal(){this.open=true;}
 close(){this.open=false;this.listeners.close?.();}
 addEventListener(e,f){this.listeners[e]=f;}
 querySelectorAll(){return all(this).filter(n=>['input','select','button'].includes(n.tag));}
 say(e){return this.listeners[e]?.({preventDefault(){}});}
}
const all=n=>[n,...n.children.flatMap(all)];
global.document={createElement:tag=>new El(tag)};
test('review gate submits only selected pupils against the original whole roster',async()=>{
 const roster=[{id:'a',name:'A',number:'1'},{id:'b',name:'B',number:'2'}], calls=[];
 const host=new El('div');
 let completed=0;
 await openBatchPromotion({host,active:()=>true,errorText:()=>'',complete:n=>{completed=n},
  call:async(...args)=>{calls.push(args);return args[0]?{moved:1}:{students:roster,targets:[{id:'next',name:'Year 8',year:'2027'}]};}});
 const dialog=host.children[0], form=all(dialog).find(n=>n.tag==='form');
 const [a,b,review]=all(dialog).filter(n=>n.type==='checkbox');
 const dest=all(dialog).find(n=>n.tag==='select');
 const submit=all(dialog).find(n=>n.textContent==='Promote selected students');
 dest.value='next';dest.say('change');b.checked=false;b.parent.parent.say('change');
 await form.say('submit');assert.equal(calls.length,1);assert.equal(submit.disabled,true);
 review.checked=true;review.say('change');assert.equal(submit.disabled,false);
 await form.say('submit');
 assert.deepEqual(calls[1],['next',['a'],['a','b']]);assert.equal(completed,1);assert.equal(host.children.length,0);
});
test('selection keeps canonical roster order and excludes foreign IDs',()=>{
 assert.deepEqual(selectionIds([{id:'a'},{id:'b'}],new Set(['b','extra','a'])),['a','b']);
});
