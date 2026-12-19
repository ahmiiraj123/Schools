import assert from 'node:assert/strict';
import fs from 'node:fs/promises';
const {PGlite}=await import(process.env.PGLITE_MODULE||'@electric-sql/pglite');
const db=new PGlite();
const A='10000000-0000-0000-0000-000000000001',B='10000000-0000-0000-0000-000000000002';
await db.exec(`
 create role anon; create role authenticated; create role service_role; create schema schools_private;
 grant usage on schema schools_private to anon,authenticated;
 create type public.school_role as enum ('owner','administrator');
 create table public.schools(id uuid primary key,slug text,name text,status text);
 create function schools_private.has_role(t uuid,roles public.school_role[]) returns boolean language sql stable as $$
  select current_setting('test.actor_role',true)=any(roles::text[]) and current_setting('test.actor_school',true)=t::text
 $$;
 insert into public.schools values ('${A}','first-school','First School','active'),('${B}','other-school','Other School','active');
`);
const readFile=name=>fs.readFile(new URL('../supabase/migrations/'+name,import.meta.url),'utf8');
await db.exec(await readFile('20261219004000_schools_public_site_settings.sql'));
await db.exec(await readFile('20261219005000_schools_public_site_analytics.sql'));
const publishData=JSON.stringify({
 home:{title:'Home',content:'Public',preset:'sage',published_at:'2026-12-19T00:00:00Z',sections:[{key:'welcome',text:'Visible introduction'}]},
 admissions:{title:'Admissions',content:'Public',preset:'sage',published_at:'2026-12-19T00:00:00Z',sections:[]},
 jobs:{title:'Jobs',content:'Public',preset:'sage',published_at:'2026-12-19T00:00:00Z',sections:[]},
});
await db.query('insert into schools_private.public_site_settings(school_id,enabled,publications) values($1,true,$3),($2,false,$3)',[A,B,publishData]);
const event=(slug='first-school',page='home',event='page_visit',consent=true,bucket=null,confirmed=null)=>
 db.query('select public.schools_record_public_site_event($1,$2,$3,$4,$5,$6) as r',[slug,page,event,consent,bucket,confirmed]).then(q=>q.rows[0].r.accepted);
const report=(school=A,days=1)=>db.query('select public.schools_public_site_analytics($1,$2) as r',[school,days]).then(q=>q.rows[0].r);
const actor=(school,role)=>db.exec(`reset role; set test.actor_school='${school}'; set test.actor_role='${role}'; set role authenticated`);
await db.exec('set role anon');
assert.equal(await event('first-school','home','page_visit',false),false);
assert.equal(await event('first-school','home','page_visit',null),false);
assert.equal(await event('first-school?email=x'),false);
assert.equal(await event('other-school'),false);
assert.equal(await event('missing-school'),false);
assert.equal(await event('first-school','about'),false);
assert.equal(await event('first-school','home','private_input'),false);
assert.equal(await event('first-school','home','scroll',true,'17'),false);
assert.equal(await event('first-school','home','active_time',true,'10m'),false);
assert.equal(await event('first-school','home','page_visit',true,'form text'),false);
assert.equal(await event('first-school','home','section_view',true,'highlights'),false);
assert.equal(await event('first-school','admissions','application_submit',true,null,false),false);
assert.equal(await event('first-school','admissions','application_submit',true,null,null),false);
assert.equal(await event('first-school','home','application_start'),false);
assert.equal(await event('first-school','home','page_visit',true,null,true),false);
assert.equal(await event(),true);
assert.equal(await event(),true);
assert.equal(await event('first-school','home','scroll',true,'50'),true);
assert.equal(await event('first-school','home','active_time',true,'30-59s'),true);
assert.equal(await event('first-school','home','section_view',true,'welcome'),true);
assert.equal(await event('first-school','admissions','portal_visit'),true);
assert.equal(await event('first-school','admissions','application_start'),true);
assert.equal(await event('first-school','admissions','application_submit',true,null,true),true);
await assert.rejects(report(),{code:'42501'});
await assert.rejects(db.query('select * from schools_private.public_site_analytics_days'),{code:'42501'});
await actor(A,'administrator');await assert.rejects(report(),{code:'42501'});
await actor(B,'owner');await assert.rejects(report(A),{code:'42501'});
assert.deepEqual((await report(B)).days[0].events,[]);
await actor(A,'owner');
await assert.rejects(report(A,31),{code:'22023'});
const res=await report(A,2);
assert.equal(res.metric_kind,'opted_in_browser_events');
assert.equal(res.time_zone,'UTC');
assert.equal(res.days.length,2);
assert.deepEqual(res.days[0].events,[]);
assert.deepEqual(res.days[1].events,[
 {page:'admissions',event:'application_start',bucket:null,count:1},
 {page:'admissions',event:'application_submit',bucket:null,count:1},
 {page:'admissions',event:'portal_visit',bucket:null,count:1},
 {page:'home',event:'active_time',bucket:'30-59s',count:1},
 {page:'home',event:'page_visit',bucket:null,count:2},
 {page:'home',event:'scroll',bucket:'50',count:1},
 {page:'home',event:'section_view',bucket:'welcome',count:1}
]);
await db.exec('reset role; update schools_private.public_site_analytics_days set accepted_events=2500; set role anon');
assert.equal(await event('first-school','jobs','portal_visit'),false);
await db.exec("reset role; update schools_private.public_site_analytics_days set day_key=day_key-30; set role anon");
assert.equal(await event(),true);
await actor(A,'owner');
assert.deepEqual((await report()).days[0].events,[{page:'home',event:'page_visit',bucket:null,count:1}]);
await db.exec("reset role; update schools_private.public_site_analytics_days set day_key=day_key-30");
await actor(A,'owner');
assert.deepEqual((await report(A,30)).days.flatMap(x=>x.events),[]);
await assert.rejects(db.query('select schools_private.prune_public_site_analytics()'),{code:'42501'});
await db.exec('reset role; select schools_private.prune_public_site_analytics()');
assert.equal((await db.query('select count(*)::int n from schools_private.public_site_analytics_days')).rows[0].n,0);
await db.exec(`update schools_private.public_site_settings set enabled=false where school_id='${A}'; set role anon`);
assert.equal(await event(),false);
await db.close();
console.log('PASS: published-only opt-in, event allowlists, verified section keys, stage separation, owner tenant isolation, rate cap, ring expiry, pruning, and disabled sites.');
