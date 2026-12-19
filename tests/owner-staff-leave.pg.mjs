import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
const {PGlite}=await import(process.env.PGLITE_MODULE||'@electric-sql/pglite');
const db=new PGlite();
const migration=name=>readFile(new URL('../supabase/migrations/'+name,import.meta.url),'utf8');
const setup=`create role authenticated; create role anon; create role service_role;
create schema auth; create schema schools_private;
grant usage on schema public,auth,schools_private to authenticated;
create type public.school_role as enum('owner','principal','vice_principal','administrator','receptionist','accountant','hr_manager','teacher','student','parent','librarian','transport_manager','driver','exam_officer','support_staff','nurse');
create table auth.users(id uuid primary key, email_confirmed_at timestamptz default now(), deleted_at timestamptz, banned_until timestamptz);
create function auth.uid() returns uuid stable language sql as $$ select nullif(current_setting('test.user',true),'')::uuid $$;
create table public.school_memberships(school_id uuid,user_id uuid,role public.school_role,active boolean default true,primary key(school_id,user_id,role));
create table schools_private.teacher_panel_preferences(school_id uuid,teacher_user_id uuid,panels text[]);
create function schools_private.has_role(tenant uuid,roles public.school_role[]) returns boolean stable language sql security definer set search_path='' as $$
 select exists(select from public.school_memberships m where m.school_id=tenant and m.user_id=auth.uid() and m.active and m.role=any(roles))
$$;
create function schools_private.planning_zone(tenant uuid) returns text language sql as $$select 'UTC'::text$$;`;
const a='10000000-0000-0000-0000-000000000001', b='10000000-0000-0000-0000-000000000002';
const owner='20000000-0000-0000-0000-000000000001', staff='20000000-0000-0000-0000-000000000002', admin='20000000-0000-0000-0000-000000000003';
const changeActor=async id=>{await db.exec('reset role');await db.query("select set_config('test.user',$1,false)",[id]);await db.exec('set role authenticated');};
const self=(school,days=0)=>db.query("select public.schools_request_staff_leave($1,current_date+$2::int,current_date+$2::int,'annual') as id",[school,days]);
const direct=school=>db.query("insert into public.school_leave_requests(school_id,starts_on,ends_on,category) values($1,current_date+2,current_date+2,'other') returning id",[school]);
const denied=error=>error.code==='42501';
try{
 await db.exec(setup);
 await db.exec(await migration('20261215235100_schools_hr_leave.sql'));
 await db.exec(await migration('20261217012500_schools_staff_self_leave.sql'));
 await db.exec(await migration('20261219011900_schools_owner_no_self_leave.sql'));
 await db.query('insert into auth.users(id) values ($1),($2),($3)',[owner,staff,admin]);
 await db.query(`insert into public.school_memberships(school_id,user_id,role) values
  ($1,$3,'owner'),($1,$3,'teacher'),($2,$3,'teacher'),($1,$4,'teacher'),($1,$5,'administrator')`,[a,b,owner,staff,admin]);
 await db.query("insert into public.school_staff_directory(school_id,user_id,staff_role,display_name) values($1,$2,'owner','Test Owner')",[a,owner]);
 await changeActor(owner);
 await assert.rejects(()=>self(a),denied);
 await assert.rejects(()=>direct(a),denied);
 assert.ok((await self(b)).rows[0].id,'owner role in school A does not prevent staff self leave in school B');
 await changeActor(staff);
 const id=(await self(a)).rows[0].id;
 assert.ok(id,'teacher can still self submit');
 assert.ok((await direct(a)).rows[0].id,'existing legitimate direct submission remains available');
 await changeActor(admin);
 assert.ok((await self(a)).rows[0].id,'administrator can still self submit');
 await changeActor(owner);
 assert.equal((await db.query('select count(*)::int as count from public.school_leave_requests where school_id=$1 and employee_id=$2',[a,owner])).rows[0].count,0);
 assert.equal((await db.query('select display_name from public.school_staff_directory where school_id=$1 and user_id=$2',[a,staff])).rows.length,1);
 await db.query("insert into public.school_leave_decisions(school_id,request_id,decision) values($1,$2,'approved')",[a,id]);
 assert.equal((await db.query('select decision from public.school_leave_decisions where school_id=$1 and request_id=$2',[a,id])).rows[0].decision,'approved');
 console.log('Owner denied on both self-service writes; teacher/admin own leave, cross-school scope, owner review and directory preserved.');
}finally{await db.close();}
