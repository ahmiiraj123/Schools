import assert from 'node:assert/strict';
import {mountTeacherTimetable} from '../school-teacher-timetable.mjs';
class N{
 constructor(tag){this.tag=tag;this.ownerDocument=doc;this.kids=[];this.events={};this.attributes={};}
 append(...nodes){this.kids.push(...nodes);} replaceChildren(...nodes){this.kids=nodes;}
 setAttribute(name,value){this.attributes[name]=value;} addEventListener(name,fn){this.events[name]=fn;}
 focus(){this.focused=true;}
}
const doc={createElement:t=>new N(t)};
const all=n=>[n,...n.kids.flatMap(all)];
const find=(n,value)=>all(n).find(p=>p.textContent===value);
const tick=()=>new Promise(r=>setImmediate(r));
const id=n=>'41000000-0000-0000-0000-'+String(n).padStart(12,'0');
const alpha=id(1),beta=id(2),other=id(3);
const classes=[{id:beta,name:'Grade 8 A',branch_name:'Bhimber'},{id:alpha,name:'Grade 8 A',branch_name:'Barnala'}];
const slot=(class_id,subject_name)=>({class_id,subject_name,begins_at:'2026-12-17T09:00Z',ends_at:'2026-12-17T10:00Z',room:'Room 1'});
const root=new N('main'), requests=[];
let live=true;
mountTeacherTimetable(root,{active:()=>live,call:async klass=>{requests.push(klass);return klass===null?{classes,time_zone:'UTC'}:{slots:klass===alpha?[slot(alpha,'Mathematics'),slot(other,'Out of scope')]:[],time_zone:'UTC'};}});
await tick();
assert.deepEqual(requests,[null]);
assert.ok(find(root,'Barnala'));assert.ok(find(root,'Bhimber'));
const card=all(root).find(n=>n.tag==='button'&&n.kids.includes(find(root,'Barnala')));
card.events.click();await tick();
assert.deepEqual(requests,[null,alpha]);
assert.ok(all(root).some(n=>n.innerHTML?.includes('Mathematics')));
assert.ok(!all(root).some(n=>n.innerHTML?.includes('Out of scope')));
find(root,'Back to linked classes').events.click();
assert.equal(card.focused,true);
all(root).find(n=>n.tag==='button'&&n.kids.includes(find(root,'Bhimber'))).events.click();await tick();
assert.ok(find(root,'No periods are scheduled for you in this class in the next 35 days.'));
live=false;
console.log('Teacher class links, scoped rows, empty class, and back navigation passed.');
const rapid=new N('main');
let release;
mountTeacherTimetable(rapid,{active:()=>true,call:klass=>klass===null?Promise.resolve({classes,time_zone:'UTC'}):klass===alpha?new Promise(resolve=>{release=resolve;}):Promise.resolve({slots:[slot(beta,'Science')],time_zone:'UTC'})});
await tick();
const select=branch=>all(rapid).find(n=>n.tag==='button'&&n.kids.includes(find(rapid,branch))).events.click();
select('Barnala');
find(rapid,'Back to linked classes').events.click();
select('Bhimber');await tick();
release({slots:[slot(alpha,'Stale maths')],time_zone:'UTC'});await tick();
assert.ok(all(rapid).some(n=>n.innerHTML?.includes('Science')));
assert.ok(!all(rapid).some(n=>n.innerHTML?.includes('Stale maths')));
