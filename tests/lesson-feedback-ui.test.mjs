import {strict as a} from 'node:assert';
import {mountLessonFeedback,mountSchoolPerformance} from '../school-lesson-feedback.mjs';
class N {
 constructor(tag){this.tag=tag;this.children=[];this.style={};this.events={};this.ownerDocument={createElement:t=>new N(t)};}
 append(n){this.children.push(n);n.parent=this;}
 replaceChildren(){this.children=[];}
 setAttribute(){}
 addEventListener(k,v){this.events[k]=v;}
 remove(){this.parent.children=this.parent.children.filter(x=>x!==this);}
 focus(){}
 all(tag){return this.children.flatMap(n=>[...(n.tag===tag?[n]:[]),...n.all(tag)]);}
}
const root=new N('main'), calls=[];
globalThis.FormData=class {get(){return '3'}};
await mountLessonFeedback(root,{call:async (method,data)=>{
 calls.push([method,data]);return method==='schools_my_lesson_feedback'?[{lesson_id:'abc',subject_name:'Math'}]:{submitted:true};
}});
a.equal(root.all('input').length,20);
const submit=root.all('form')[0].events.submit;
await submit({preventDefault(){}});
await submit({preventDefault(){}});
a.equal(calls.length,2);
a.equal(calls[1][1].p_lesson_id,'abc');
a.equal(root.all('form').length,0);
a.ok(root.all('p').some(n=>n.textContent?.includes('submitted')));
const dashboard=new N('main');
await mountSchoolPerformance(dashboard,{call:async()=>[{month:'2026-01-01',school_environment:3,school_resources:5,student_id:'not drawn'}]});
a.deepEqual(dashboard.all('meter').map(n=>n.value),[3,5]);
await mountSchoolPerformance(new N('main'),{call:async()=>{throw Error('offline')}});
