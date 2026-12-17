import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
const {PGlite}=await import(process.env.PGLITE_MODULE||'@electric-sql/pglite');
const db=new PGlite();
const u=n=>'43000000-0000-0000-0000-'+String(n).padStart(12,'0');
const [school,other,branch,b2,bOther,c1,c2,c3,teacher,peer,student,wrongClass,manager,parent,otherTeacher]=Array.from({length:15},(_,i)=>u(i+1));
const q=s=>"'"+s+"'";
await db.exec(`
create role anon; create role authenticated;
create schema auth;create schema schools_private;
create table auth.users(id uuid primary key);
create function auth.uid() returns uuid language sql stable as $$select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid$$;
create type public.school_role as enum ('owner','principal','vice_principal','administrator','teacher','student','parent');
create table public.schools(id uuid primary key);
create table public.school_branches(school_id uuid,id uuid,name text,primary key(school_id,id));
create table public.school_classes(school_id uuid,id uuid,branch_id uuid,name text,primary key(school_id,id));
create table public.school_teacher_subjects(school_id uuid,class_id uuid,teacher_user_id uuid);
create table public.school_students(school_id uuid,class_id uuid,user_id uuid);
create table public.school_memberships(school_id uuid,user_id uuid,role public.school_role,active boolean);
create function schools_private.has_role(uuid,public.school_role[] default null) returns boolean
 language sql stable security definer as $$select exists(select from public.school_memberships m where m.school_id=$1 and m.user_id=auth.uid() and m.active and ($2 is null or m.role=any($2)))$$;
grant usage on schema auth,schools_private to authenticated;
insert into auth.users values ${[teacher,peer,student,wrongClass,manager,parent,otherTeacher].map(id=>'('+q(id)+')').join(',')};
insert into schools values (${q(school)}),(${q(other)});
insert into school_branches values (${q(school)},${q(branch)},'Barnala'),(${q(school)},${q(b2)},'Bhimber'),(${q(other)},${q(bOther)},'Other');
insert into school_classes values (${q(school)},${q(c1)},${q(branch)},'Grade 8A'),(${q(school)},${q(c2)},${q(b2)},'Grade 5'),(${q(other)},${q(c3)},${q(bOther)},'Grade 3');
insert into school_teacher_subjects values (${q(school)},${q(c1)},${q(teacher)}),(${q(school)},${q(c2)},${q(peer)}),(${q(other)},${q(c3)},${q(otherTeacher)});
insert into school_students values (${q(school)},${q(c1)},${q(student)}),(${q(school)},${q(c2)},${q(wrongClass)});
insert into school_memberships values
 (${q(school)},${q(teacher)},'teacher',true),(${q(school)},${q(peer)},'teacher',true),
 (${q(school)},${q(student)},'student',true),(${q(school)},${q(wrongClass)},'student',true),
 (${q(school)},${q(manager)},'owner',true),(${q(school)},${q(parent)},'parent',true),
 (${q(other)},${q(otherTeacher)},'teacher',true);
`);
const readMigration=name=>db.exec(readFileSync(new URL('../migrations/'+name,import.meta.url),'utf8'));
await readMigration('20261215232500_schools_operations.sql');
await readMigration('20261217036000_schools_teacher_class_announcements.sql');
const claim=id=>db.exec(`set role authenticated; set request.jwt.claim.sub=${q(id)}`);
const call=async(action='list',input={},b=null,s=school)=>(await db.query('select public.schools_class_announcements($1,$2,$3,$4) value',[s,b,action,JSON.stringify(input)])).rows[0].value;
const expectCode=code=>error=>error.code===code;
await claim(manager);
await db.exec(`insert into public.school_announcements(school_id,title,body,audience) values(${q(school)},'Official only','Office notice','student');`);
await assert.rejects(call('post',{class_id:c1,title:'Manager',body:'Not a teacher'}),expectCode('42501'));
await claim(teacher);
const options=await call('classes');
assert.deepEqual(options.map(x=>x.class_id),[c1]);
assert.deepEqual(await call('classes',{},b2),[]);
await assert.rejects(call('post',{class_id:c1,title:'Class notice',body:'Reader test',audience:'all'}),expectCode('22023'));
await assert.rejects(call('post',{class_id:c2,title:'Not linked',body:'Blocked'}),expectCode('42501'));
await assert.rejects(call('post',{class_id:c1,title:'Wrong branch',body:'Blocked'},b2),expectCode('42501'));
await assert.rejects(call('list',{},bOther),expectCode('22023'));
await assert.rejects(call('list',{},null,other),expectCode('42501'));
await assert.rejects(db.exec(`insert into public.school_announcements(school_id,title,body) values(${q(school)},'Fake official','Blocked')`),expectCode('42501'));
const saved=await call('post',{class_id:c1,title:' Class notice ',body:'Reader test'},branch);
assert.ok(saved.id);
for(const [actor,visible] of [[teacher,true],[peer,false],[student,true],[wrongClass,false],[manager,true]]){
 await claim(actor);assert.equal((await call()).length,visible?1:0);
}
await claim(student);
assert.equal((await db.query('select title from public.school_announcements')).rows[0].title,'Official only');
assert.equal((await call())[0].title,'Class notice');
assert.equal((await call({},{}).catch(e=>e.code)),'22023');
assert.deepEqual(await call('list',{},b2),[]);
await assert.rejects(call('post',{class_id:c1,title:'Student',body:'Blocked'}),expectCode('42501'));
await claim(parent);await assert.rejects(call(),expectCode('42501'));
await db.exec(`reset role; delete from public.school_teacher_subjects where teacher_user_id=${q(teacher)}`);
await claim(teacher);assert.deepEqual(await call('classes'),[]);assert.deepEqual(await call(),[]);
await assert.rejects(call('post',{class_id:c1,title:'Unlinked',body:'Blocked'}),expectCode('42501'));
await db.exec('reset role; set role anon;');
await assert.rejects(call(),expectCode('42501'));
await db.close();
console.log('Teacher announcements: existing official policies, own-class publishing and reading, audience, branch, tenant and revocation passed.');
