import test from 'node:test';
import assert from 'node:assert/strict';
import {mountSchoolHr} from '../school-hr-leave.mjs';

function element(tag) {
 const n={tag,children:[],textContent:'',value:'',
  append(...nodes){this.children.push(...nodes);},
  replaceChildren(...nodes){this.children=nodes;},
  contains(other){return this===other||this.children.some(child=>child.contains?.(other));},
  querySelector(sel){return sel==='[role=status]'?find(this,x=>x.role==='status'):null;},
  setAttribute(k,v){this[k]=v;},
  removeAttribute(k){delete this[k];},
  addEventListener(k,fn){this['on'+k]=fn;},
  add(o){if(!this.children.length)this.value=o.value;this.append(o);}
 };
 return n;
}
function find(node,predicate){
 if(predicate(node))return node;
 for(const child of node.children??[]){const got=find(child,predicate);if(got)return got;}
}
const school='10000000-0000-0000-0000-000000000001';
const teacher='10000000-0000-0000-0000-000000000002';
const request='10000000-0000-0000-0000-000000000003';
const date='2099-01-01';
test('teacher with no directory entry can request owned staff leave and refresh using live session token',async()=>{
 const oldDoc=globalThis.document,oldOption=globalThis.Option,oldFetch=globalThis.fetch;
 const requests=[];
 let count=0,pending=false;
 const head=element('head');
 globalThis.document={createElement:element,head,querySelector(sel){return sel==='link[data-hr-style]'?find(head,x=>x.tag==='link'&&Object.hasOwn(x,'data-hr-style')):null;}};globalThis.Option=class{constructor(text,value){this.textContent=text;this.value=value;}};
 globalThis.fetch=async (url,opts)=>{
  requests.push({url:String(url),method:opts.method,body:opts.body?JSON.parse(opts.body):null,token:opts.headers.Authorization});
  let payload=[];
  if(String(url).endsWith('/rpc/schools_request_staff_leave')){
   pending=true;payload=request;
  }
  if(String(url).includes('/school_leave_requests?')&&pending)payload=[{id:request,employee_id:teacher,starts_on:date,ends_on:date,category:'personal'}];
  if(String(url).includes('/school_staff_directory?')&&pending)payload=[{user_id:teacher,staff_role:'teacher',display_name:'Teacher'}];
  return {ok:true,json:async()=>payload};
 };
 try{
  const root=Object.assign(element('main'),{isConnected:true});
  await mountSchoolHr(root,{url:'https://schools.example',key:'key',token:'initial',getToken:()=>String(++count),schoolId:school,userId:teacher,roles:['teacher']});
  const form=find(root,x=>x.tag==='form'&&find(x,y=>y.textContent==='Request leave for yourself'));
  assert.ok(form,'a teacher without a staff directory record can open the form');
  for(const child of form.children){
   if(child.tag!=='label')continue;
   const control=child.children[0];control.value=control.type==='date'?date:'personal';
  }
  await form.onsubmit({preventDefault(){}});
  const post=requests.find(x=>x.method==='POST');
  assert.ok(post.url.endsWith('rpc/schools_request_staff_leave'));
  assert.deepEqual(post.body,{p_school_id:school,p_starts_on:date,p_ends_on:date,p_category:'personal'});
  assert.ok(find(root,x=>x.textContent.includes('Leave request submitted for approval.')));
  const item=find(root,x=>x.tag==='article'&&find(x,y=>y.textContent==='personal leave'));
  assert.ok(item,'submitted personal leave is rendered');
  assert.ok(find(item,x=>x.textContent==='pending'));
  assert.equal(head.children.length,1,'stylesheet is mounted once across repaint');
  assert.ok(requests.length>=6);
  assert.ok(requests.every((r,i)=>r.token==='Bearer '+(i+1)),'uses the supplied token helper even after repaint');
  assert.ok(!find(root,x=>x.textContent==='Save decision'));
 }finally{globalThis.document=oldDoc;globalThis.Option=oldOption;globalThis.fetch=oldFetch;}
});

test('Owner sees review and directory only, even when initial view requests My Leave or Owner also teaches',async()=>{
 const oldDoc=globalThis.document,oldOption=globalThis.Option,oldFetch=globalThis.fetch;
 const head=element('head');
 globalThis.document={createElement:element,head,querySelector(){return null;}};
 globalThis.Option=class{constructor(text,value){this.textContent=text;this.value=value;}};
 const calls=[];
 globalThis.fetch=async (url,opts)=>{calls.push([String(url),opts.method]);return {ok:true,json:async()=>[]};};
 try{
  for(const roles of [['owner'],['owner','teacher'],['administrator'],['teacher']]){
   const root=Object.assign(element('main'),{isConnected:true});
   await mountSchoolHr(root,{url:'https://schools.example',key:'key',token:'test',schoolId:school,userId:teacher,roles,initialView:'my'});
   const owner=roles.includes('owner'), manager=owner||roles.includes('administrator');
   assert.equal(Boolean(find(root,x=>x.textContent==='My Leave')),!owner,roles.join('/'));
   assert.equal(Boolean(find(root,x=>x.textContent==='Request leave for yourself')),!owner,roles.join('/'));
   assert.equal(Boolean(find(root,x=>x.textContent==='Staff Directory')),manager,roles.join('/'));
   assert.equal(Boolean(find(root,x=>x.textContent==='Review Requests')),manager,roles.join('/'));
   if(owner)assert.equal(find(root,x=>x.tag==='button'&&x.textContent==='Review Requests')['aria-pressed'],'true');
  }
  assert.ok(!calls.some(([url])=>url.endsWith('rpc/schools_request_staff_leave')));
 }finally{globalThis.document=oldDoc;globalThis.Option=oldOption;globalThis.fetch=oldFetch;}
});
