import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import vm from 'node:vm';
import test from 'node:test';
const js=readFileSync(new URL('../workspace.js',import.meta.url),'utf8');
const fn=js.slice(js.indexOf('async function studentClassPage('),js.indexOf('async function classDirectoryPage('))
 .replace("import('./school-my-class-dashboard.mjs?v=1')",'getDashboard()');
const own='6b320b8e-1258-4daf-9655-6bf2d28df49a',student='7b320b8e-1258-4daf-9655-6bf2d28df49a';
function harness(rows){
 const state={school:{id:'school-a'},account:{id:'student-a'},screen:'My Class'};
 const calls=[],screen={},mount=[];
 const context={state,screen,studentOnly:()=>true,still:()=>true,
  uuid:x=>x===own||x===student||x==='elsewhere',ApiError:Error,
  records:async(...args)=>{calls.push(args);
   if(args[0]==='school_students')return rows;
   if(args[0]==='school_classes')return [{id:'elsewhere',name:'Unrelated class'},{id:own,name:'Grade 8 A'}];
   throw Error('Unexpected request');
  },
  getDashboard:async()=>({mountMyClass:async(_root,opts)=>{mount.push(opts);await opts.loadDetails();await opts.loadParticipants(0);}}),
  rpc:async(...args)=>{calls.push(args);return {};},$:()=>null,
  title:(a,b)=>a+' '+b,empty:x=>x,refreshButtons:()=>'',escapeText:String};
 return {calls,screen,mount,load:vm.runInNewContext(fn+'\nstudentClassPage',context)};
}
test('My Class resolves its own student and calls only the assigned class guard',async()=>{
 const h=harness([{id:student,class_id:own}]);await h.load(12,'');
 assert.equal(h.calls[0][0],'school_students');assert.equal(h.calls[0][2].filters.user_id,'student-a');
 assert.equal(h.calls[0][2].school,'school-a');assert.equal(h.calls[1][2].filters.id,own);
 assert.equal(h.calls[2][1].p_expected_class_id,own);assert.equal(h.calls[3][1].p_expected_class_id,own);
 assert.equal(h.mount[0].assigned.name,'Grade 8 A');
});
test('no or ambiguous assignment never opens another class',async()=>{
 for(const rows of [[],[{id:student,class_id:own},{id:student,class_id:'elsewhere'}]]){
  const h=harness(rows);await h.load(12,'');assert.equal(h.calls.length,1);assert.match(h.screen.innerHTML,/assigned class/i);
 }
});
test('student route is distinct and generic Classes remains for other roles',()=>{
 assert.match(js,/'My Class':studentOnly/);
 assert.match(js,/'Classes':\(\)=>!studentOnly\(\)&&role\(/);
 assert.match(js,/if\(name==='My Class'\)\{await studentClassPage\(run,notice\);return;\}/);
});
