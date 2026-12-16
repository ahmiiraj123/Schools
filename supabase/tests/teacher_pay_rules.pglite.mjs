import {readFileSync} from 'node:fs';
const {PGlite}=await import(process.env.PGLITE_MODULE||'@electric-sql/pglite');
const db=new PGlite();
const src=name=>readFileSync(new URL('../migrations/'+name,import.meta.url),'utf8');
await db.exec(`
create role anon;create role authenticated;create role service_role;
create schema auth;create schema schools_private;grant usage on schema auth,schools_private to authenticated;
create table auth.users(id uuid primary key,email text,email_confirmed_at timestamptz,banned_until timestamptz,deleted_at timestamptz);
create function auth.uid() returns uuid language sql stable as $$select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid$$;
create type public.school_role as enum ('owner','principal','vice_principal','administrator','receptionist','accountant','hr_manager','teacher','librarian','transport_manager','driver','exam_officer','support_staff','nurse','student','parent');
create table public.schools(id uuid primary key,status text);
create table public.school_settings(school_id uuid primary key,currency text);
create table public.school_memberships(school_id uuid,user_id uuid,role public.school_role,active boolean,primary key(school_id,user_id,role));
create table public.school_staff_directory(school_id uuid,user_id uuid,staff_role public.school_role,display_name text,primary key(school_id,user_id));
create function schools_private.has_role(uuid,public.school_role[]) returns boolean language sql stable security definer as $$
 select exists(select from public.school_memberships m join public.schools s on s.id=m.school_id
  where m.school_id=$1 and m.user_id=auth.uid() and m.role=any($2) and m.active and s.status='active')
$$;
create table schools_private.audit_log(school_id uuid, action text,target_id uuid);
create function schools_private.log_write(uuid,text,uuid) returns void language sql security definer as $$
 insert into schools_private.audit_log values($1,$2,$3)
$$;
`);
await db.exec(src('20261215235600_schools_payroll.sql'));
const billing=src('20261217009500_schools_international_billing.sql');
await db.exec(billing.slice(billing.indexOf('create table schools_private.fee_currencies'),billing.indexOf('alter table public.school_class_monthly_fees')));
await db.exec(src('20261217018000_schools_teacher_pay_rules.sql'));
await db.exec(readFileSync(new URL('teacher_pay_rules.sql',import.meta.url),'utf8'));
console.log('Teacher pay rules: payroll roles only, tenant scope, both pay bases, exact minor units, audited without changing payroll passed.');
await db.close();
