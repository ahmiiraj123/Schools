import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import vm from 'node:vm';
import test from 'node:test';
const js=readFileSync(new URL('../workspace.js',import.meta.url),'utf8');
const fn=js.slice(js.indexOf('async function studentClassPage('),js.indexOf('async function classDirectoryPage('));
const own='6b320b8e-1258-4daf-9655-6bf2d28df49a';
function harness(rows,opts={}){
 const state={school:{id:'school-a'},account:{id:'student-a'},screen:'My Class'};
 const calls=[],screen={};
 const context={state,screen,studentOnly:()=>!opts.staff,still:()=>!opts.stale,
  uuid:x=>x===own||x==='elsewhere',records:async(...args)=>{
   calls.push(args);
   if(args[0]==='school_students')return rows;
   if(args[0]==='school_classes')return [{id:'elsewhere',name:'Unrelated class'},{id:own,name:'Grade 8 A',academic_year:'2026–27',school_branches:{name:'Barnala'}}];
   if(args[0]==='school_class_subjects')return [{school_subjects:{name:'Maths'}},{school_subjects:{name:'English'}}];
   throw Error('Unexpected request');
  },
  rpc:async()=>({enabled:true,names:['Classmate A'],has_more:false}),$:()=>null, title:(a,b)=>a+' '+b,empty:x=>x,refreshButtons:()=>'',escapeText:String};
 return {calls,screen,load:vm.runInNewContext(fn+'\nstudentClassPage',context)};
}
test('student My Class fetches and shows only the assigned class and its subjects',async()=>{
 const h=harness([{class_id:own}]);await h.load(12,'');
 assert.equal(h.calls[0][0],'school_students');assert.equal(h.calls[0][2].filters.user_id,'student-a');
 assert.equal(h.calls[0][2].school,'school-a');assert.equal(h.calls[1][2].filters.id,own);assert.equal(h.calls[2][2].filters.class_id,own);
 assert.match(h.screen.innerHTML,/My Class/);assert.match(h.screen.innerHTML,/Grade 8 A/);assert.match(h.screen.innerHTML,/Maths/);
 assert.match(h.screen.innerHTML,/Classmate A/);assert.doesNotMatch(h.screen.innerHTML,/Unrelated class|Timetable/);assert.equal(h.calls.length,3);
});
test('no or ambiguous assignment never opens another class',async()=>{
 for(const rows of [[],[{class_id:own},{class_id:'elsewhere'}]]){
  const h=harness(rows);await h.load(12,'');assert.equal(h.calls.length,1);assert.match(h.screen.innerHTML,/assigned class/i);
 }
});
test('student route is distinct and generic Classes remains for other roles',()=>{
 assert.match(js,/'My Class':studentOnly/);
 assert.match(js,/'Classes':\(\)=>!studentOnly\(\)&&role\(/);
 assert.match(js,/if\(name==='My Class'\)\{await studentClassPage\(run,notice\);return;\}/);
});
