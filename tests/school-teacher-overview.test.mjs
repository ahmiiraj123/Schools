import test from 'node:test';
import assert from 'node:assert/strict';
import {mountTeacherOverview} from '../school-teacher-overview.mjs';

const doc={createElement(tag){return {tag,ownerDocument:doc,children:[],listeners:{},attributes:{},textContent:'',
 get childElementCount(){return this.children.length;},
 append(...items){this.children.push(...items);},replaceChildren(...items){this.children=items;},
 setAttribute(name,value){this.attributes[name]=value;},addEventListener(name,fn){this.listeners[name]=fn;}
};}};
function flatten(n){return [n,...n.children.flatMap(flatten)];}
function text(root){return flatten(root).map(n=>n.textContent).join(' ');}
const dashboard={summary:{total:5,present:2,late:0,absent:1,excused:1,unmarked:1},classes:[{id:'a',name:'Grade 1',branch_name:'North',subjects:[{name:'Maths'}],summary:{total:5}}]};
const scheduled={id:'l',class_id:'a',class_name:'Grade 1',subject_name:'Maths',begins_at:'2026-12-16T10:00:00Z',ends_at:'2026-12-16T11:00:00Z'};
test('loads only scoped overview RPCs and renders assigned classes, periods and allowed links',async()=>{
 const root=doc.createElement('main'),calls=[],navigated=[];let active=true;
 await mountTeacherOverview(root,{
  schoolId:'s',branchId:'b',branchName:'North',current:()=>active,panels:['attendance','Students'],
  navigate:panel=>navigated.push(panel),rpc:async(name,args)=>{
   calls.push([name,args]);return name.endsWith('dashboard')?dashboard:[scheduled,{...scheduled,id:'other',class_id:'other',class_name:'Unlinked Grade 9'}];
  }
 });
 assert.deepEqual(calls.map(([name])=>name),['schools_attendance_subject_dashboard','schools_attendance_lessons']);
 assert.deepEqual(calls.map(([,scope])=>scope),[
  {p_school_id:'s',p_day:new Date().toISOString().slice(0,10),p_branch_id:'b'},
  {p_school_id:'s',p_day:new Date().toISOString().slice(0,10),p_branch_id:'b'}
 ]);
 assert.match(text(root),/North.*UTC/);assert.match(text(root),/Grade 1.*Maths/);
 assert.doesNotMatch(text(root),/Unlinked Grade 9|Open classes|Open timetable/);
 const buttons=flatten(root).filter(n=>n.tag==='button');assert.equal(buttons.length,2);
 buttons.find(x=>x.textContent==='Open attendance').listeners.click();
 assert.deepEqual(navigated,['Attendance']);
 active=false;buttons[0].listeners.click();assert.deepEqual(navigated,['Attendance']);
});
test('a missing response is distinguished from a real empty timetable',async()=>{
 const root=doc.createElement('main');
 await mountTeacherOverview(root,{schoolId:'s',rpc:async(name)=>{if(name.endsWith('dashboard'))throw Error('offline');return [];},errorText:()=> 'Try reloading.'});
 assert.match(text(root),/Linked classes — Could not load classes/);
 assert.match(text(root),/Your linked classes could not load[.] Try reloading[.]/);
 assert.match(text(root),/no assigned periods scheduled for today/);
 assert.doesNotMatch(text(root),/No classes are linked/);
});
test('a branch or session transition discards late responses',async()=>{
 const root=doc.createElement('main');let active=true,release;
 const response=new Promise(resolve=>{release=resolve;});
 const done=mountTeacherOverview(root,{schoolId:'s',branchId:'b',current:()=>active,rpc:()=>response});
 await Promise.resolve();active=false;
 root.replaceChildren(Object.assign(doc.createElement('p'),{textContent:'Different branch'}));
 release(dashboard);await done;
 assert.equal(text(root).trim(),'Different branch');
});
