import test from 'node:test';
import assert from 'node:assert/strict';
import {mountSchoolSecurity} from '../school-security.mjs';
class Node {
 constructor(tag,doc){this.tag=tag;this.ownerDocument=doc;this.nodes=[];this.handlers=new Map();this.textContent='';}
 append(...nodes){this.nodes.push(...nodes);}
 replaceChildren(...nodes){this.nodes=nodes;this.textContent='';}
 setAttribute(k,v){this[k]=v;}
 addEventListener(event,handler){this.handlers.set(event,handler);}
 click(){return this.handlers.get('click')?.();}
 get all(){return [this,...this.nodes.flatMap(n=>n.all)];}
 get copy(){return this.all.map(n=>n.textContent).join(' ');}
}
const doc={createElement:tag=>new Node(tag,doc)};
const root=()=>doc.createElement('main');
const button=(page,label)=>page.all.find(n=>n.tag==='button'&&n.textContent===label);

test('renders only safe signed-in account metadata and available actions',async()=>{
 const page=root(),moves=[];
 mountSchoolSecurity(page,{current:()=>true,email:'account@example.invalid',authenticator:'not_enabled',
  canEnroll:true,enroll:()=>moves.push('enroll'),signOut:()=>moves.push('sign-out'),
  platform:'hidden platform info',session:{access_token:'hidden token'}});
 assert.match(page.copy,/account@example\.invalid/);
 assert.match(page.copy,/Not set up/);
 const recovery=page.all.find(n=>n.tag==='a');
 assert.equal(recovery.href,'./account.html');
 assert.equal(recovery.textContent,'Reset password by email');
 assert.equal(recovery.handlers.size,0);
 await button(page,'Set up authenticator').click();
 await button(page,'Sign out of this session').click();
 assert.deepEqual(moves,['enroll','sign-out']);
 assert.doesNotMatch(page.copy,/hidden platform|hidden token|Change password|Sign out everywhere|Manage devices/);
});
test('enabled and unavailable enrollment are correctly distinguished',()=>{
 const page=root();
 mountSchoolSecurity(page,{current:()=>true,authenticator:'enabled',canEnroll:true,enroll:()=>{}});
 assert.match(page.copy,/Enabled/);
 assert.equal(button(page,'Set up authenticator'),undefined);
 mountSchoolSecurity(page,{current:()=>true,authenticator:'unknown'});
 assert.match(page.copy,/Status unavailable/);
 assert.match(page.copy,/Email not available/);
 assert.equal(button(page,'Set up authenticator'),undefined);
 assert.equal(button(page,'Sign out of this session'),undefined);
});
test('late clicks after account or screen change cannot call handlers',async()=>{
 const page=root(),moves=[];
 let current=true;
 mountSchoolSecurity(page,{current:()=>current,authenticator:'not_enabled',canEnroll:true,
  enroll:()=>moves.push('enroll'),signOut:()=>moves.push('sign-out')});
 current=false;
 await button(page,'Set up authenticator').click();
 await button(page,'Sign out of this session').click();
 assert.deepEqual(moves,[]);
});
test('an action failure does not expose service errors or credentials',async()=>{
 const page=root();
 mountSchoolSecurity(page,{current:()=>true,authenticator:'not_enabled',canEnroll:true,
  enroll:async()=>{throw new Error('Sensitive service response');}});
 await button(page,'Set up authenticator').click();
 assert.match(page.copy,/Could not open authenticator setup/);
 assert.doesNotMatch(page.copy,/Sensitive service response/);
 assert.equal(button(page,'Set up authenticator').disabled,false);
});
