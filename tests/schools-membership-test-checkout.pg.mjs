import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
const {PGlite}=await import(process.env.PGLITE_MODULE||'@electric-sql/pglite');
const db=new PGlite();
const owner='10000000-0000-0000-0000-000000000001',teacher='10000000-0000-0000-0000-000000000002',
  school='20000000-0000-0000-0000-000000000001',foreign='20000000-0000-0000-0000-000000000002',plan='30000000-0000-0000-0000-000000000001';
try {
 await db.exec(`
 create role anon; create role authenticated; create role service_role;
 create schema auth; create schema schools_private;
 create function auth.uid() returns uuid language sql stable as $$ select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid $$;
 create function auth.jwt() returns jsonb language sql stable as $$ select jsonb_build_object('aal',current_setting('request.jwt.claim.aal',true)) $$;
 create function schools_private.membership_today() returns date language sql stable as $$ select date '2026-12-19' $$;
 create table public.schools(id uuid primary key,status text);
 create table public.school_memberships(school_id uuid,user_id uuid,role text,active boolean);
 create table schools_private.subscription_plans(id uuid primary key,status text,billing_interval text,price_minor bigint,currency text);
 create table public.school_plan_assignments(school_id uuid,ended_at timestamptz,ends_on date);
 create table schools_private.plan_requests(school_id uuid,status text);
 insert into public.schools values ('${school}','active'),('${foreign}','active');
 insert into public.school_memberships values ('${school}','${owner}','owner',true),('${school}','${teacher}','teacher',true);
 insert into schools_private.subscription_plans values ('${plan}','active','monthly',5000,'GBP');`);
 const migration=new URL('../supabase/migrations/20261219012250_schools_membership_test_checkout.sql',import.meta.url);
 await db.exec(await readFile(migration,'utf8'));
 await db.query("insert into schools_private.membership_stripe_test_prices values ($1,'price_SyntheticMonthly',5000,'GBP')",[plan]);
 const actor=id=>db.query('select public.schools_membership_test_checkout_actor($1) as value',[id]);
 const prices=(user=owner,id=school)=>db.query('select public.schools_membership_test_checkout_price($1,$2,$3) as value',[user,id,plan]);
 const as=async (role,sub,aal)=>db.exec(`reset role; set role ${role};set request.jwt.claim.sub='${sub}';set request.jwt.claim.aal='${aal}'`);
 await as('anon',owner,'aal2');await assert.rejects(actor(school),/permission denied/);
 await as('authenticated',owner,'aal1');await assert.rejects(actor(school),/verified school owner/);
 await as('authenticated',teacher,'aal2');await assert.rejects(actor(school),/verified school owner/);
 await as('authenticated',owner,'aal2');assert.deepEqual((await actor(school)).rows[0].value,{actor_id:owner});
 await assert.rejects(actor(foreign),/verified school owner/);
 await assert.rejects(prices(),/permission denied/);
 await assert.rejects(db.query('select * from schools_private.membership_stripe_test_prices'),/permission denied/);
 await as('service_role',owner,'aal2');assert.deepEqual((await prices()).rows[0].value,{price_id:'price_SyntheticMonthly',amount_minor:5000,currency:'GBP'});
 await assert.rejects(prices(teacher),/verified school owner/);await assert.rejects(prices(owner,foreign),/verified school owner/);
 await db.exec(`reset role; insert into public.school_plan_assignments values ('${school}',null,'2027-01-19');`);
 await as('authenticated',owner,'aal2');await assert.rejects(actor(school),/verified school owner/);
 await db.exec(`reset role; delete from public.school_plan_assignments; insert into schools_private.plan_requests values ('${school}','pending');`);
 await as('service_role',owner,'aal2');await assert.rejects(prices(),/verified school owner/);
 await db.exec(`reset role; delete from schools_private.plan_requests; update schools_private.subscription_plans set billing_interval='yearly';`);
 await as('service_role',owner,'aal2');await assert.rejects(prices(),/No approved monthly test Price/);
 console.log('Sandbox checkout SQL verified Owner AAL2, tenant scope, pre-entitlement, private mapping and pending/manual protection.');
}finally{await db.close();}
