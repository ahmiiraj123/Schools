import assert from 'node:assert/strict';
import fs from 'node:fs/promises';
const {PGlite}=await import(process.env.PGLITE_MODULE||'@electric-sql/pglite');
const db=new PGlite(),D='10000000-0000-0000-0000-000000000001',X='10000000-0000-0000-0000-000000000002';
const origin='https://schools-workspace-live.pages.dev';
const load=name=>fs.readFile(new URL('../supabase/migrations/'+name,import.meta.url),'utf8');
await db.exec(`
 create role anon; create role authenticated; create role service_role; create schema schools_private;
 grant usage on schema schools_private to anon,authenticated;
 create type public.school_role as enum ('owner','administrator');
 create table public.schools(id uuid primary key,slug text,name text,status text);
 create function schools_private.has_role(t uuid,roles public.school_role[]) returns boolean language sql stable as $$
  select current_setting('test.actor_role',true)=any(roles::text[]) and current_setting('test.actor_school',true)=t::text
 $$;
 insert into public.schools values ('${D}','dsc','Synthetic Dawn','active'),('${X}','other-school','Other School','active');
`);
for(const n of ['20261219004000_schools_public_site_settings.sql','20261219005000_schools_public_site_analytics.sql','20261219013300_schools_dawn_static_analytics.sql'])await db.exec(await load(n));
const setHeaders=async json=>await db.query("select set_config('request.headers',$1,false)",[json]);
const canonical=(slug,page)=>db.query("select public.schools_record_public_site_event($1,$2,'page_visit',true) as r",[slug,page]).then(q=>q.rows[0].r.accepted);
const event=(route='/dawn-science-school',type='page_visit',consent=true,bucket=null)=>
 db.query('select public.schools_record_dawn_static_site_event($1,$2,$3,$4) as r',[route,type,consent,bucket]).then(q=>q.rows[0].r.accepted);
const report=school=>db.query('select public.schools_public_site_analytics($1,1) as r',[school]).then(q=>q.rows[0].r);
await db.exec('set role anon');
assert.equal(await event(),false);
await setHeaders('broken');assert.equal(await event(),false);
await setHeaders(JSON.stringify({origin:'https://preview.invalid'}));assert.equal(await event(),false);
await setHeaders(JSON.stringify({origin}));
for(const slug of ['dsc','other-school'])for(const page of ['home','about','branches','admissions','jobs','contact'])assert.equal(await canonical(slug,page),false);
for(const p of ['/school/dsc','/school/other-school/about','/dawn-science-school.html?name=x','/app','/dawn-science-school-admin','https://schools-workspace-live.pages.dev/dawn-science-school'])assert.equal(await event(p),false);
for(const consent of [false,null])assert.equal(await event(undefined,undefined,consent),false);
assert.equal(await event(undefined,'page_visit',true,'private text'),false);
assert.equal(await event(undefined,'application_submit'),false);
assert.equal(await event(undefined,'section_view',true,'welcome'),false);
assert.equal(await event(undefined,'scroll',true,'17'),false);
assert.equal(await event(),true);assert.equal(await event('/dawn-science-school-about.html'),true);
assert.equal(await event('/dawn-science-school-about','scroll',true,'50'),true);
await assert.rejects(report(D),{code:'42501'});
await assert.rejects(db.query('select * from schools_private.public_site_analytics_days'),{code:'42501'});
await db.exec(`reset role; set test.actor_school='${X}'; set test.actor_role='owner'; set role authenticated`);
await assert.rejects(report(D),{code:'42501'});assert.deepEqual((await report(X)).days[0].events,[]);
await db.exec(`reset role; set test.actor_school='${D}'; set test.actor_role='owner'; set role authenticated`);
assert.deepEqual((await report(D)).days[0].events,[
 {page:'about',event:'page_visit',bucket:null,count:1},{page:'about',event:'scroll',bucket:'50',count:1},
 {page:'home',event:'page_visit',bucket:null,count:1}
]);
await db.exec('reset role; update schools_private.public_site_analytics_days set accepted_events=2500; set role anon');
assert.equal(await event(),false);
await db.exec("reset role; update public.schools set status='closed' where slug='dsc'; set role anon");
assert.equal(await event(),false);
await db.exec("reset role; update public.schools set status='active' where slug='dsc'; update public.schools set slug='dsc' where slug='other-school'; set role anon");
assert.equal(await event(),false);
await db.close();
console.log('Passed: fixed static routes/origin, opt-in, canonical unpublished denial, restricted real counters, scoped Owner reads, aggregate cap and inactive/duplicate denial.');
