import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
const {PGlite}=await import(process.env.PGLITE_MODULE||'@electric-sql/pglite');
const db=new PGlite();
const id=n=>'10000000-0000-4000-8000-'+String(n).padStart(12,'0');
const [school,other,closed,teacher,parent,former,outsider]=[1,2,3,4,5,6,7].map(id);
const jpg='/9j/4AAQSkZJRgABAQAAAQABAAD/2wBDAAgGBgcGBQgHBwcJCQgKDBQNDAsLDBkSEw8UHRofHh0aHBwgJC4nICIsIxwcKDcpLDAxNDQ0Hyc5PTgyPC4zNDL/2wBDAQkJCQwLDBgNDRgyIRwhMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjL/wAARCAAQABADASIAAhEBAxEB/8QAHwAAAQUBAQEBAQEAAAAAAAAAAAECAwQFBgcICQoL/8QAtRAAAgEDAwIEAwUFBAQAAAF9AQIDAAQRBRIhMUEGE1FhByJxFDKBkaEII0KxwRVS0fAkM2JyggkKFhcYGRolJicoKSo0NTY3ODk6Q0RFRkdISUpTVFVWV1hZWmNkZWZnaGlqc3R1dnd4eXqDhIWGh4iJipKTlJWWl5iZmqKjpKWmp6ipqrKztLW2t7i5usLDxMXGx8jJytLT1NXW19jZ2uHi4+Tl5ufo6erx8vP09fb3+Pn6/8QAHwEAAwEBAQEBAQEBAQAAAAAAAAECAwQFBgcICQoL/8QAtREAAgECBAQDBAcFBAQAAQJ3AAECAxEEBSExBhJBUQdhcRMiMoEIFEKRobHBCSMzUvAVYnLRChYkNOEl8RcYGRomJygpKjU2Nzg5OkNERUZHSElKU1RVVldYWVpjZGVmZ2hpanN0dXZ3eHl6goOEhYaHiImKkpOUlZaXmJmaoqOkpaanqKmqsrO0tba3uLm6wsPExcbHyMnK0tPU1dbX2Nna4uPk5ebn6Onq8vP09fb3+Pn6/9oADAMBAAIRAxEAPwDi6KKK+ZP3E//Z', updateJpg='/9j/4AAQSkZJRgABAQAAAQABAAD/2wBDAAgGBgcGBQgHBwcJCQgKDBQNDAsLDBkSEw8UHRofHh0aHBwgJC4nICIsIxwcKDcpLDAxNDQ0Hyc5PTgyPC4zNDL/2wBDAQkJCQwLDBgNDRgyIRwhMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjL/wAARCAAQABADASIAAhEBAxEB/8QAHwAAAQUBAQEBAQEAAAAAAAAAAAECAwQFBgcICQoL/8QAtRAAAgEDAwIEAwUFBAQAAAF9AQIDAAQRBRIhMUEGE1FhByJxFDKBkaEII0KxwRVS0fAkM2JyggkKFhcYGRolJicoKSo0NTY3ODk6Q0RFRkdISUpTVFVWV1hZWmNkZWZnaGlqc3R1dnd4eXqDhIWGh4iJipKTlJWWl5iZmqKjpKWmp6ipqrKztLW2t7i5usLDxMXGx8jJytLT1NXW19jZ2uHi4+Tl5ufo6erx8vP09fb3+Pn6/8QAHwEAAwEBAQEBAQEBAQAAAAAAAAECAwQFBgcICQoL/8QAtREAAgECBAQDBAcFBAQAAQJ3AAECAxEEBSExBhJBUQdhcRMiMoEIFEKRobHBCSMzUvAVYnLRChYkNOEl8RcYGRomJygpKjU2Nzg5OkNERUZHSElKU1RVVldYWVpjZGVmZ2hpanN0dXZ3eHl6goOEhYaHiImKkpOUlZaXmJmaoqOkpaanqKmqsrO0tba3uLm6wsPExcbHyMnK0tPU1dbX2Nna4uPk5ebn6Onq8vP09fb3+Pn6/9oADAMBAAIRAxEAPwDxyiiiv3E8w//Z', wide='/9j/4AAQSkZJRgABAQAAAQABAAD/2wBDAAgGBgcGBQgHBwcJCQgKDBQNDAsLDBkSEw8UHRofHh0aHBwgJC4nICIsIxwcKDcpLDAxNDQ0Hyc5PTgyPC4zNDL/2wBDAQkJCQwLDBgNDRgyIRwhMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjL/wAARCAABAgEDASIAAhEBAxEB/8QAHwAAAQUBAQEBAQEAAAAAAAAAAAECAwQFBgcICQoL/8QAtRAAAgEDAwIEAwUFBAQAAAF9AQIDAAQRBRIhMUEGE1FhByJxFDKBkaEII0KxwRVS0fAkM2JyggkKFhcYGRolJicoKSo0NTY3ODk6Q0RFRkdISUpTVFVWV1hZWmNkZWZnaGlqc3R1dnd4eXqDhIWGh4iJipKTlJWWl5iZmqKjpKWmp6ipqrKztLW2t7i5usLDxMXGx8jJytLT1NXW19jZ2uHi4+Tl5ufo6erx8vP09fb3+Pn6/8QAHwEAAwEBAQEBAQEBAQAAAAAAAAECAwQFBgcICQoL/8QAtREAAgECBAQDBAcFBAQAAQJ3AAECAxEEBSExBhJBUQdhcRMiMoEIFEKRobHBCSMzUvAVYnLRChYkNOEl8RcYGRomJygpKjU2Nzg5OkNERUZHSElKU1RVVldYWVpjZGVmZ2hpanN0dXZ3eHl6goOEhYaHiImKkpOUlZaXmJmaoqOkpaanqKmqsrO0tba3uLm6wsPExcbHyMnK0tPU1dbX2Nna4uPk5ebn6Onq8vP09fb3+Pn6/9oADAMBAAIRAxEAPwD3+iiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKAP//Z';
await db.exec(`
 create role authenticated; create role anon;
 create schema auth; create schema schools_private;
 grant usage on schema public,auth,schools_private to authenticated;
 create table auth.users(id uuid primary key);
 create table public.schools(id uuid primary key,active boolean);
 create type public.school_role as enum ('teacher','parent','student');
 create table public.school_memberships(school_id uuid,user_id uuid,role public.school_role,active boolean,entitled boolean);
 create function auth.uid() returns uuid language sql stable as $$select nullif(current_setting('app.actor',true),'')::uuid$$;
 create function schools_private.has_role(tenant uuid,roles public.school_role[] default null) returns boolean language sql stable security definer set search_path='' as $$
 select exists(select 1 from public.school_memberships m join public.schools s on s.id=m.school_id
 where m.school_id=tenant and m.user_id=auth.uid() and m.active and m.entitled and s.active and (roles is null or m.role=any(roles)))$$;
 insert into auth.users values ('${teacher}'),('${parent}'),('${former}'),('${outsider}');
 insert into public.schools values ('${school}',true),('${other}',true),('${closed}',false);
 insert into public.school_memberships values
 ('${school}','${teacher}','teacher',true,true),('${other}','${teacher}','teacher',true,true),
 ('${school}','${parent}','parent',true,true),('${school}','${former}','student',false,true),
 ('${closed}','${teacher}','teacher',true,true);
`);
await db.exec(readFileSync(new URL('../supabase/migrations/20261219000500_schools_my_profile_photo.sql',import.meta.url),'utf8'));
const actor=async(who,role='authenticated')=>db.exec(`reset role; set role ${role}; set app.actor='${who}'`);
const call=(schoolId=school,action='read',value=null)=>db.query('select public.schools_my_profile_photo($1,$2,$3) as data',[schoolId,action,value]).then(r=>r.rows[0].data);
const empty={jpeg_base64:null}, denied={code:'42501'}, invalid={code:'22023'};
await actor(teacher);
assert.deepEqual(await db.query('select public.schools_my_profile_photo($1) as data',[school]).then(x=>x.rows[0].data),empty);
assert.deepEqual(await call(school,'save',jpg),{jpeg_base64:jpg});
assert.deepEqual(await call(),{jpeg_base64:jpg});
assert.deepEqual(await call(other),empty);
assert.deepEqual(await call(other,'save',updateJpg),{jpeg_base64:updateJpg});
await assert.rejects(call(closed,'save',jpg),denied);
await assert.rejects(db.query('select * from schools_private.profile_photos'),denied);
await assert.rejects(call(school,'save',null),invalid);
await assert.rejects(call(school,'save','data:image/jpeg;base64,'+jpg),invalid);
await assert.rejects(call(school,'save',Buffer.from('<svg/>').toString('base64')),invalid);
await assert.rejects(call(school,'save',Buffer.from([255,216,255,217]).toString('base64')),invalid);
await assert.rejects(call(school,'save',wide),invalid);
await assert.rejects(call(school,'save','A'.repeat(88000)),invalid);
await assert.rejects(call(school,'remove',jpg),invalid);
await assert.rejects(call(school,'read',jpg),invalid);
await assert.rejects(call(school,'anything'),invalid);
assert.deepEqual(await call(),{jpeg_base64:jpg});
assert.deepEqual(await call(school,'save',updateJpg),{jpeg_base64:updateJpg});
await actor(parent);
assert.deepEqual(await call(),empty);
assert.deepEqual(await call(school,'save',jpg),{jpeg_base64:jpg});
await assert.rejects(call(other,'save',jpg),denied);
await actor(teacher);
assert.deepEqual(await call(school,'remove'),empty);
assert.deepEqual(await call(school,'remove'),empty);
assert.deepEqual(await call(other),{jpeg_base64:updateJpg});
await actor(parent);
assert.deepEqual(await call(),{jpeg_base64:jpg});
await db.exec(`reset role; update public.school_memberships set entitled=false where user_id='${parent}'`);
await actor(parent); await assert.rejects(call(),denied);
await actor(former); await assert.rejects(call(),denied);
await actor(outsider); await assert.rejects(call(school,'save',jpg),denied);
await actor(''); await assert.rejects(call(),denied);
await actor(teacher,'anon'); await assert.rejects(call(),denied);
await db.close();
console.log('PASS: own JPEG CRUD, same-user school separation, no cross-user/table access, role lifecycle/entitlement, canonical input, malformed and oversized pictures.');
