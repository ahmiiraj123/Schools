import test from 'node:test';
import assert from 'node:assert/strict';
import {mountTeacherMyProfile,validateTeacherProfile} from '../school-teacher-my-profile.mjs';

const doc={createElement:tag=>{
 const v={tag,children:[],ownerDocument:doc,textContent:'',value:'',
  append(...nodes){this.children.push(...nodes)},replaceChildren(...nodes){this.children=nodes},
  setAttribute(k,x){this[k]=x},addEventListener(k,callback){this[k]=callback},
  contains(n){return this===n||this.children.some(c=>c.contains?.(n))}
 };
 return v;
}};
function find(n,p){return p(n)?n:n.children?.map(c=>find(c,p)).find(Boolean);}
const school='10000000-0000-0000-0000-000000000001';

test('teacher can edit own preferences, but login identity, role and HR name never enter a save payload',async()=>{
 const root=doc.createElement('main'),calls=[];
 const previous=globalThis.fetch;
 globalThis.fetch=async (url,options)=>{
  calls.push({url:String(url),options,body:JSON.parse(options.body)});
  const write=String(url).includes('schools_save_my_teacher_profile');
  return {ok:true,json:async()=>({preferred_name:write?'Ms Patel':'',contact_phone:write?'+44 20 1234 5678':'',bio:write?'Math teacher':'',login_email:'teacher@example.test',role:'teacher',official_display_name:'Official Patel'})};
 };
 try{
  await mountTeacherMyProfile(root,{schoolId:school,url:'https://test.example',key:'anon-key',getToken:()=>String(calls.length+1)});
  assert.ok(find(root,x=>x.textContent==='teacher@example.test'&&x.tag==='dd'));
  assert.ok(find(root,x=>x.textContent==='Teacher'&&x.tag==='dd'));
  assert.ok(find(root,x=>x.textContent==='Official Patel'&&x.tag==='dd'));
  find(root,x=>x.name==='preferred_name').value=' Ms Patel ';
  find(root,x=>x.name==='contact_phone').value=' +44 20 1234 5678 ';
  find(root,x=>x.name==='bio').value='Math teacher';
  await find(root,x=>x.tag==='form').submit({preventDefault(){}});
  assert.ok(calls[0].url.endsWith('/schools_my_teacher_profile'));
  assert.deepEqual(calls[0].body,{p_school_id:school});
  assert.ok(calls[1].url.endsWith('/schools_save_my_teacher_profile'));
  assert.deepEqual(calls[1].body,{p_school_id:school,p_preferred_name:'Ms Patel',p_contact_phone:'+44 20 1234 5678',p_bio:'Math teacher'});
  assert.equal(calls[1].options.headers.Authorization,'Bearer 2');
  assert.ok(find(root,x=>x.textContent==='Profile saved.'));
 }finally{globalThis.fetch=previous;}
});

test('empty fields clear optional information, only valid phone and bounded text are accepted',()=>{
 assert.deepEqual(validateTeacherProfile(' ',' ',' '),{p_preferred_name:null,p_contact_phone:null,p_bio:null});
 assert.equal(validateTeacherProfile('A B','<bad>','').error,'Enter a phone number with 5–15 digits, or leave it blank.');
 assert.ok(validateTeacherProfile('A\u0001 B','','').error);
 assert.ok(validateTeacherProfile('','','x'.repeat(501)).error);
});
