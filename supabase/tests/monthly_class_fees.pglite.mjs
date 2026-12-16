import {readFileSync} from 'node:fs';
const {PGlite}=await import(process.env.PGLITE_MODULE||'@electric-sql/pglite');
const db=new PGlite();
const src=f=>readFileSync(new URL('../migrations/'+f,import.meta.url),'utf8');
await db.exec(`
create role anon;create role authenticated;create schema auth;create schema schools_private;grant usage on schema auth,schools_private to authenticated;
create function auth.uid() returns uuid language sql stable as $$select '50000000-0000-4000-8000-000000000001'::uuid$$;
create type public.school_role as enum ('owner','administrator','accountant','student','parent');
create function schools_private.has_role(t uuid,roles public.school_role[]) returns boolean language sql stable as $$select t='10000000-0000-4000-8000-000000000001'::uuid and nullif(current_setting('qa.role',true),'')::public.school_role=any(roles)$$;
create function schools_private.planning_zone(uuid) returns text language sql stable as $$select 'UTC'::text$$;
create table schools_private.guardians(school_id uuid,student_id uuid,guardian_user_id uuid);
create table public.schools(id uuid primary key,status text);
create table public.school_settings(school_id uuid,currency text);
create table public.school_classes(school_id uuid,id uuid,branch_id uuid,name text,primary key(school_id,id));
create table public.school_students(school_id uuid,id uuid,class_id uuid,user_id uuid,display_name text,primary key(school_id,id));
grant select on public.school_students,public.school_classes to authenticated;
`);
await db.exec(src('20261215233000_schools_fee_ledger.sql'));
const refunds=src('20261216000050_schools_fee_refunds.sql');
await db.exec(refunds.slice(0,refunds.indexOf('create or replace function public.schools_record_fee_payment'))+'commit;');
try {await db.exec(src('20261217008500_schools_monthly_class_fees.sql'));} catch(e){if(e.code!=='ENOENT')throw e;}
try {await db.exec(src('20261217009000_schools_simple_class_fee.sql'));} catch(e){if(e.code!=='ENOENT')throw e;}
await db.exec(readFileSync(new URL('monthly_class_fees.sql',import.meta.url),'utf8'));
console.log('Full current-month fees, stable invoices on transfer and exactly-once extras verified.');
await db.exec(readFileSync(new URL('simple_class_fee.sql',import.meta.url),'utf8'));
await db.close();
