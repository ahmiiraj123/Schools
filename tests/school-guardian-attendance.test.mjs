import {test} from 'node:test';
import assert from 'node:assert/strict';
import {guardianAttendanceChildren,mountGuardianAttendanceCalendar} from '../school-guardian-attendance.mjs';
const first={id:'10000000-0000-0000-0000-000000000001',display_name:'First Child'};
const second={id:'10000000-0000-0000-0000-000000000002',display_name:'Second Child'};
const tick=()=>new Promise(resolve=>setImmediate(resolve));
class Fake{
 constructor(tag){this.tag=tag;this.children=[];this.listeners={};this.ownerDocument={createElement:t=>new Fake(t)};}
 append(...items){this.children.push(...items);}
 replaceChildren(...items){this.children=items;}
 setAttribute(){}
 addEventListener(name,fn){this.listeners[name]=fn;}
}
test('single child auto loads; selector is unnecessary and invalid entries are filtered',async()=>{
 assert.deepEqual(guardianAttendanceChildren([first,first,{id:'junk',display_name:'Never shown'}]),[first]);
 const root=new Fake('main'),requests=[];
 await mountGuardianAttendanceCalendar(root,{
  call:async (method,args)=>{requests.push([method,args]);return method.endsWith('children')?[first]:{};},
  mountCalendar:async (_,options)=>{assert.equal(options.detailsDialog,true);return options.rpc('schools_my_attendance_summary',{p_anchor:null,p_student_id:second.id});}});
 assert.equal(root.children[0].hidden,true);
 assert.deepEqual(requests,[['schools_guardian_attendance_children',{}],['schools_guardian_attendance_summary',{p_anchor:null,p_student_id:first.id}]]);
});
test('changing child invalidates old calendar and a revoked link clears visible panel',async()=>{
 const root=new Fake('main'),views=[],requests=[];
 await mountGuardianAttendanceCalendar(root,{
  call:async (method,args)=>{requests.push([method,args]);if(method.endsWith('children'))return [first,second];throw Object.assign(Error('private error detail'),{code:'42501'});},
  mountCalendar:async (_,opts)=>{views.push(opts);}
 });
 const [header,status,frame]=root.children,picker=header.children[0].children[0];
 assert.equal(header.hidden,false);
 assert.deepEqual(picker.children.map(c=>c.textContent),['First Child','Second Child']);
 picker.value=second.id;picker.listeners.change();await tick();
 assert.equal(views[0].current(),false);assert.equal(views[1].current(),true);
 await assert.rejects(views[0].rpc('schools_my_attendance_day',{p_day:'2026-12-02'}));
 await assert.rejects(views[1].rpc('schools_my_attendance_day',{p_day:'2026-12-02'}),{code:'42501'});
 assert.equal(requests.length,2);
 assert.deepEqual(requests[1],['schools_guardian_attendance_day',{p_student_id:second.id,p_day:'2026-12-02'}]);
 assert.equal(views[1].current(),false);
 assert.equal(header.hidden,true);assert.equal(picker.children.length,0);
 assert.equal(frame.children[0].textContent,'Refresh linked children');
 assert.doesNotMatch(status.textContent,/private error detail/);
});
