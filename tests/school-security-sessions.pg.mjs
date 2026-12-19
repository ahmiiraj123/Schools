import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
const {PGlite}=await import(process.env.PGLITE_MODULE||'@electric-sql/pglite');
const db=new PGlite();
const id=n=>'00000000-0000-0000-0000-'+String(n).padStart(12,'0');
const own=id(1),other=id(2),current=id(3),otherSession=id(4);
const setup=`create role authenticated;create role anon;create role service_role;
create schema auth;create schema schools_private;
grant usage on schema schools_private to authenticated;
create function auth.uid() returns uuid stable language sql as $$select nullif(current_setting('test.actor',true),'')::uuid$$;
create function auth.jwt() returns jsonb stable language sql as $$select nullif(current_setting('test.claims',true),'')::jsonb$$;
create table auth.sessions(
 id uuid primary key,user_id uuid,created_at timestamptz,refreshed_at timestamptz,not_after timestamptz,
 user_agent text,ip inet,refresh_token_hmac_key text
);`;
const scope=async (actor,session,isAnonymous=false)=>{
 await db.exec('reset role');
 await db.query("select set_config('test.actor',$1,false),set_config('test.claims',$2,false)",
 [actor,JSON.stringify({session_id:session,is_anonymous:isAnonymous})]);
 await db.exec('set role authenticated');
};
const load=()=>db.query('select public.schools_my_signin_sessions() as result').then(r=>r.rows[0].result);
const denied=e=>e.code==='42501';
try{
 await db.exec(setup);
 await db.exec(await readFile(new URL('../supabase/migrations/20261219012820_schools_my_signin_sessions.sql',import.meta.url),'utf8'));
 const add=async(n,user,agent,refresh=null,expires=null)=>db.query(
  "insert into auth.sessions values($1,$2,'2026-03-01T10:00Z',$3,$4,$5,'192.0.2.1','sensitive-token-fixture')",
  [id(n),user,refresh,expires,agent]);
 await add(3,own,'Mozilla/5.0 (Macintosh; Intel Mac OS X) Version/15.0 Safari/123');
 await add(4,other,'Mozilla/5.0 (X11; Linux x86_64) Firefox/128','2026-03-01T11:00Z');
 await add(5,own,'Mozilla/5.0 (iPhone; CPU iPhone OS) CriOS/123 Safari/123','2026-03-01T13:00Z');
 await add(6,own,'Mozilla/5.0 (Windows NT 10.0) Chrome/128 Edg/128','2026-03-01T17:00Z');
 await add(7,own,'This should never leave auth: personal-fixture-agent','2026-03-01T19:00Z','2026-01-01T01:00Z');
 await add(8,own,'Not a known browser or device: another-agent');
 await scope(own,current);
 const data=await load();
 assert.equal(data.has_more,false);
 assert.deepEqual(data.sessions.map(x=>[x.device,x.browser,x.current]),[
  ['mac','safari',true],['windows','edge',false],['iphone','chrome',false],['unknown','unknown',false]
 ]);
 assert.equal(data.sessions[0].last_refreshed_at,null);
 assert.equal(data.sessions[2].last_refreshed_at,'2026-03-01T13:00:00+00:00');
 assert.deepEqual(Object.keys(data.sessions[0]).sort(),['browser','created_at','current','device','last_refreshed_at']);
 assert.doesNotMatch(JSON.stringify(data),/192\.0\.2|sensitive-token|personal-fixture-agent|another-agent|Firefox|user_agent/);
 await assert.rejects(()=>db.query('select * from auth.sessions'),denied);
 await scope(other,current);await assert.rejects(load,denied);
 await scope(own,otherSession);await assert.rejects(load,denied);
 await scope(own,null);await assert.rejects(load,denied);
 await scope(own,current,true);await assert.rejects(load,denied);
 await db.exec('reset role;set role anon');await assert.rejects(load,denied);
 await db.exec('reset role');
 for(let i=11;i<=32;i++)await add(i,own,null);
 await scope(own,current);
 const capped=await load();
 assert.equal(capped.has_more,true);assert.equal(capped.sessions.length,20);assert.equal(capped.sessions[0].current,true);
 await db.exec('reset role');await db.query('delete from auth.sessions where id=$1',[current]);
 await scope(own,current);await assert.rejects(load,denied);
 console.log('Sign-in sessions are limited to the current account; sanitized, capped, with no raw metadata, no anonymous or revoked session access, and truthful null for no recorded refresh.');
}finally{await db.close();}
