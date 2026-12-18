import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { PGlite } from '@electric-sql/pglite';
const db=new PGlite();
const S='10000000-0000-4000-8000-000000000001',T='10000000-0000-4000-8000-000000000002';
const C='20000000-0000-4000-8000-000000000001',D='20000000-0000-4000-8000-000000000002';
const U='30000000-0000-4000-8000-000000000001',P='30000000-0000-4000-8000-000000000002',A='30000000-0000-4000-8000-000000000003';
await db.exec(`
 create role anon; create role authenticated; create schema auth; create schema schools_private;
 grant usage on schema public,auth,schools_private to authenticated;
 create type public.school_role as enum ('student','teacher','parent');
 create table public.schools(id uuid primary key,slug text,status text);
 create table public.school_memberships(school_id uuid,user_id uuid,role public.school_role,active bool);
 create table public.school_students(school_id uuid,id uuid,class_id uuid,user_id uuid,display_name text,student_number text);
 create function auth.uid() returns uuid language sql stable as \$\$select nullif(current_setting('app.actor',true),'')::uuid\$\$;
 create function schools_private.has_role(tenant uuid,roles public.school_role[]) returns bool language sql stable security definer as \$\$
 select exists (select 1 from public.school_memberships m join public.schools s on s.id=m.school_id where m.school_id=tenant and m.user_id=auth.uid() and m.active and m.role=any(roles) and s.status='active')
 \$\$;
 insert into public.schools values ('${S}','dsc','active'),('${T}','other','active');
 insert into public.school_memberships values ('${S}','${U}','student',true),('${T}','${U}','student',true),('${S}','${P}','parent',true),('${S}','${A}','student',false);
 insert into public.school_students values
 ('${S}',gen_random_uuid(),'${C}','${U}','Student One','SECRET1'),
 ('${S}',gen_random_uuid(),'${C}',null,'Classmate','SECRET2'),
 ('${S}',gen_random_uuid(),'${D}',null,'Different Class','SECRET3'),
 ('${T}',gen_random_uuid(),'${C}','${U}','Different School','SECRET4');
 `);
const migration=readFileSync(new URL('../supabase/migrations/20261218231400_schools_my_class_participants.sql',import.meta.url),'utf8');
await db.exec(migration);
await db.exec(`set role authenticated; set app.actor='${U}'`);
const call=(school,cls,offset=0)=>db.query('select public.schools_my_class_participants($1,$2,$3) as data',[school,cls,offset]).then(x=>x.rows[0].data);
assert.deepEqual(await call(S,C),{enabled:true,names:['Classmate','Student One'],has_more:false});
await assert.rejects(call(S,D),{code:'42501'});
assert.deepEqual(await call(T,C),{enabled:false,names:[],has_more:false});
await assert.rejects(db.query('select * from public.school_students'),{code:'42501'});
await db.exec(`set app.actor='${P}'`);await assert.rejects(call(S,C),{code:'42501'});
await db.exec(`set app.actor='${A}'`);await assert.rejects(call(S,C),{code:'42501'});
await db.exec("reset role; set role anon");await assert.rejects(call(S,C),{code:'42501'});
await db.close();
console.log('PASS: names only; own class only; other school disabled; parent, inactive and anonymous denied.');
