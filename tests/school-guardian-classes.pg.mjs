import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
const {PGlite}=await import(process.env.PGLITE_MODULE||'@electric-sql/pglite');
const db=new PGlite();
const id=n=>'00000000-0000-4000-8000-'+String(n).padStart(12,'0');
const a=id(1),b=id(2),guardian=id(11),second=id(12),c1=id(101),c2=id(102),cOther=id(103);
try{
 await db.exec(`create role anon;create role authenticated;create role service_role;create schema auth;create schema schools_private;
 create type public.school_role as enum ('parent','teacher');
 create function auth.uid() returns uuid language sql stable as $$select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid$$;
 create table public.school_memberships(school_id uuid,user_id uuid,role public.school_role,active boolean);
 create function schools_private.has_role(uuid,public.school_role[]) returns boolean language sql stable as $$select exists(select from public.school_memberships m where m.school_id=$1 and m.user_id=auth.uid() and m.role=any($2) and m.active)$$;
 create table public.school_branches(school_id uuid,id uuid,name text);
 create table public.school_classes(school_id uuid,id uuid,name text,academic_year text,branch_id uuid);
 create table public.school_students(school_id uuid,id uuid,class_id uuid,display_name text);
 create table schools_private.guardians(school_id uuid,student_id uuid,guardian_user_id uuid,verified_at timestamptz);
 create table public.school_subjects(school_id uuid,id uuid,name text);
 create table public.school_class_subjects(school_id uuid,class_id uuid,subject_id uuid);
 create table public.school_teacher_subjects(school_id uuid,class_id uuid,subject_id uuid,teacher_user_id uuid);
 create table public.school_staff_directory(school_id uuid,user_id uuid,display_name text,contact text);
 insert into school_memberships values ('${a}','${guardian}','parent',true),('${b}','${guardian}','parent',true),('${a}','${second}','teacher',true);
 insert into school_branches values ('${a}','${id(201)}','North branch');
 insert into school_classes values ('${a}','${c1}','Grade 6','2026–27','${id(201)}'),('${a}','${c2}','Grade 7','2026–27','${id(201)}'),('${a}','${cOther}','Not linked','2026–27',null),('${b}','${c1}','Other tenant','2026–27',null);
 insert into school_students values ('${a}','${id(31)}','${c1}','Linked A'),('${a}','${id(32)}','${c1}','Linked B'),('${a}','${id(33)}','${c2}','Linked C'),('${a}','${id(34)}','${cOther}','Unverified pupil'),('${a}','${id(35)}','${c1}','Classmate hidden'),('${b}','${id(36)}','${c1}','Foreign pupil');
 insert into schools_private.guardians values ('${a}','${id(31)}','${guardian}',now()),('${a}','${id(32)}','${guardian}',now()),('${a}','${id(33)}','${guardian}',now()),('${a}','${id(34)}','${guardian}',null),('${b}','${id(36)}','${second}',now());
 insert into school_subjects values ('${a}','${id(301)}','Maths'),('${b}','${id(301)}','Foreign course'),('${a}','${id(302)}','Creative Art');
 insert into school_class_subjects values ('${a}','${c1}','${id(301)}'),('${a}','${c1}','${id(302)}'),('${a}','${cOther}','${id(301)}'),('${b}','${c1}','${id(301)}');
 insert into school_memberships values ('${a}','${id(51)}','teacher',true),('${a}','${id(52)}','teacher',false),('${a}','${id(53)}','teacher',true),
 ('${a}','${id(54)}','teacher',true),('${b}','${id(51)}','teacher',true),('${b}','${id(55)}','teacher',true),('${a}','${id(56)}','teacher',true);
 insert into school_staff_directory values ('${a}','${id(51)}','Assigned Teacher','private-contact'),
 ('${b}','${id(51)}','Other tenant staff','private-contact'),('${a}','${id(52)}','Inactive teacher','private-contact'),
 ('${a}','${id(53)}','foreign@example.invalid','private-contact'),('${a}','${id(54)}','${id(54)}','private-contact'),
 ('${b}','${id(55)}','Foreign School Teacher','private-contact'),('${a}','${id(56)}','Unlinked Class Teacher','private-contact');
 insert into school_teacher_subjects values ('${a}','${c1}','${id(301)}','${id(51)}'),('${a}','${c1}','${id(301)}','${id(52)}'),
 ('${a}','${c1}','${id(301)}','${id(53)}'),('${a}','${c1}','${id(301)}','${id(54)}'),
 ('${b}','${c1}','${id(301)}','${id(55)}'),('${a}','${cOther}','${id(301)}','${id(56)}');`);
 await db.exec(await readFile(new URL('../supabase/migrations/20261219010600_schools_guardian_classes.sql',import.meta.url),'utf8'));
 await db.exec(await readFile(new URL('../supabase/migrations/20261219012320_schools_guardian_class_teacher_names.sql',import.meta.url),'utf8'));
 const rpc=async school=>(await db.query('select public.schools_guardian_classes($1) as result',[school])).rows[0].result;
 await db.exec('set role anon');await assert.rejects(rpc(a),/permission denied/);
 await db.exec(`set role authenticated; set request.jwt.claim.sub='${guardian}';`);
 const results=await rpc(a);
 assert.equal(results.length,2);assert.deepEqual(results[0].children,[{name:'Linked A'},{name:'Linked B'}]);assert.deepEqual(results[0].subjects,['Creative Art','Maths']);
 assert.deepEqual(results[0].subject_details,[{name:'Creative Art',teacher_names:[]},{name:'Maths',teacher_names:['Assigned Teacher']}]);
 assert.doesNotMatch(JSON.stringify(results),/private-contact|Other tenant|Inactive teacher|@example|Foreign School Teacher|Unlinked Class Teacher/);
 assert.equal(JSON.stringify(results).includes('Classmate'),false);assert.equal(JSON.stringify(results).includes('Unverified'),false);
 assert.deepEqual(await rpc(b),[]); // Parent belongs to both schools, but has no verified pupils in B.
 await db.exec(`set request.jwt.claim.sub='${second}';`);await assert.rejects(rpc(a),/unavailable/);
 await db.exec(`reset role; update schools_private.guardians set verified_at=null where school_id='${a}' and student_id='${id(33)}'; set role authenticated; set request.jwt.claim.sub='${guardian}';`);
 assert.equal((await rpc(a)).length,1);
 await db.exec(`reset role; update public.school_memberships set active=false where school_id='${a}' and user_id='${guardian}'; set role authenticated;`);
 await assert.rejects(rpc(a),/unavailable/);
 console.log('Guardian access SQL passed: classes deduplicated, verified pupils only, cross-tenant and deactivation held.');
}finally{await db.close();}
