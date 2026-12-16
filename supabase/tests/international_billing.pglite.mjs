import {readFileSync} from 'node:fs';
const {PGlite}=await import(process.env.PGLITE_MODULE||'@electric-sql/pglite');
const db=new PGlite();
const src=f=>readFileSync(new URL('../migrations/'+f,import.meta.url),'utf8');
await db.exec(`
create role anon;create role authenticated;create role service_role;create schema auth;create schema schools_private;grant usage on schema auth,schools_private to authenticated;
create function auth.jwt() returns jsonb language sql stable as $$select jsonb_build_object('aal',coalesce(nullif(current_setting('qa.aal',true),''),'aal1'))$$;
create function schools_private.log_write(uuid,text,uuid) returns void language sql as $$select$$;
create function auth.uid() returns uuid language sql stable as $$select '50000000-0000-4000-8000-000000000001'::uuid$$;
create type public.school_role as enum ('owner','administrator','accountant','student','parent');
create function schools_private.has_role(t uuid,roles public.school_role[]) returns boolean language sql stable as $$select t='10000000-0000-4000-8000-000000000001'::uuid and nullif(current_setting('qa.role',true),'')::public.school_role=any(roles)$$;
create function schools_private.planning_zone(uuid) returns text language sql stable as $$select 'UTC'::text$$;
create table schools_private.guardians(school_id uuid,student_id uuid,guardian_user_id uuid);
create table public.schools(id uuid primary key,status text,name text default 'Fixture School');
create table public.school_settings(school_id uuid primary key,currency text,timezone text,language text,brand_name text,updated_at timestamptz);
create table public.school_classes(school_id uuid,id uuid,branch_id uuid,name text,primary key(school_id,id));
create table public.school_students(school_id uuid,id uuid,class_id uuid,user_id uuid,display_name text,student_number text,primary key(school_id,id));
grant select on public.school_students,public.school_classes to authenticated;
`);
await db.exec(src('20261215233000_schools_fee_ledger.sql'));
const refunds=src('20261216000050_schools_fee_refunds.sql');
await db.exec(refunds);
await db.exec(src('20261216001000_bank_payment_slips.sql'));
try {await db.exec(src('20261217008500_schools_monthly_class_fees.sql'));} catch(e){if(e.code!=='ENOENT')throw e;}
try {await db.exec(src('20261217009000_schools_simple_class_fee.sql'));} catch(e){if(e.code!=='ENOENT')throw e;}
await db.exec(readFileSync(new URL('monthly_class_fees.sql',import.meta.url),'utf8'));
console.log('Full current-month fees, stable invoices on transfer and exactly-once extras verified.');
await db.exec(readFileSync(new URL('simple_class_fee.sql',import.meta.url),'utf8'));
await db.exec(src('20261217009500_schools_international_billing.sql'));
await db.exec(readFileSync(new URL('international_billing.sql',import.meta.url),'utf8'));
console.log('PASS: local invoices; legacy GBP fallback; PKR and USD bank instructions; historical precision; FX guard; owner MFA; student isolation.');
await db.exec(src('20261217010000_schools_preview_bank_statement.sql'));
await db.exec(readFileSync(new URL('preview_bank_statement.sql',import.meta.url),'utf8'));
console.log('PASS: verified-owner-only statement preview, tenant isolation and no payment writes.');
await db.exec(src("20261217010500_schools_bank_csv_import.sql"));
await db.exec(readFileSync(new URL("bank_csv_import.sql",import.meta.url),"utf8"));
console.log("PASS: saved mappings, verified-owner import, partial and full payment, stale checks and dedupe.");
await db.close();
