import test from 'node:test';
import assert from 'node:assert/strict';
import {mountClassAnnouncements} from '../school-class-announcements.mjs';
const id=n=>'42000000-0000-0000-0000-'+String(n).padStart(12,'0');
class Node{
 constructor(tag,doc){this.tag=tag;this.ownerDocument=doc;this.nodes=[];this.attrs={};this.events={};this.style={};this.textContent='';this.value='';}
 append(...nodes){this.nodes.push(...nodes);}
 replaceChildren(...nodes){this.nodes=nodes;}
 setAttribute(k,v){this.attrs[k]=v;}
 addEventListener(k,fn){this.events[k]=fn;}
 focus(){}
}
const doc={createElement(tag){return new Node(tag,doc);}};
const all=n=>[n,...n.nodes.flatMap(all)];
const get=(n,tag)=>all(n).find(node=>node.tag===tag);
const notice={id:id(2),class_id:id(1),class_name:'Grade 8A',title:'Fixture class news',body:'<b>Not HTML</b>',published_at:'2026-12-17T12:00:00Z'};
test('teacher can only submit an offered class, preserving drafts on denied post',async()=>{
 const root=doc.createElement('main'),writes=[];
 await mountClassAnnouncements(root,{canPost:true,current:()=>true,call:async(action,input)=>{
  if(action==='classes')return [{class_id:id(1),class_name:'Grade 8A',branch_name:'Barnala'}];
  if(action==='list')return [notice];
  writes.push(input);throw Error('stale link');
 }});
 const form=get(root,'form'),classId=get(form,'select'),message=get(form,'textarea'),heading=get(form,'input');
 classId.value=id(9);heading.value='Homework notice';message.value='Please bring the book.';
 await form.events.submit({preventDefault(){}});assert.equal(writes.length,0);
 classId.value=id(1);await form.events.submit({preventDefault(){}});
 assert.deepEqual(writes,[{class_id:id(1),title:'Homework notice',body:'Please bring the book.'}]);
 assert.equal(message.value,'Please bring the book.');
 assert.ok(all(root).some(n=>n.textContent===notice.body));
});
test('student sees class announcements with no post controls or class roster request',async()=>{
 const root=doc.createElement('main'),calls=[];
 await mountClassAnnouncements(root,{canPost:false,current:()=>true,call:async action=>{calls.push(action);return [notice];}});
 assert.equal(get(root,'form'),undefined);
 assert.deepEqual(calls,['list']);
 assert.ok(all(root).some(n=>n.textContent==='Class announcements'));
});
test('successful teacher post clears form and refreshes scoped feed',async()=>{
 const root=doc.createElement('main'),calls=[];
 await mountClassAnnouncements(root,{canPost:true,current:()=>true,call:async(action,input)=>{
  calls.push([action,input]);
  if(action==='classes')return [{class_id:id(1),class_name:'Grade 8A'}];
  if(action==='post')return {id:id(2)};
  return [notice];
 }});
 const form=get(root,'form');get(form,'select').value=id(1);get(form,'input').value='A';get(form,'textarea').value='B';
 await form.events.submit({preventDefault(){}});
 assert.equal(get(form,'textarea').value,'');
 assert.equal(calls.filter(([action])=>action==='list').length,2);
});
