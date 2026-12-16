import {readFileSync} from 'node:fs';
const {PGlite}=await import(process.env.PGLITE_MODULE||'@electric-sql/pglite');
const db=new PGlite();
const source=(name)=>readFileSync(new URL('../migrations/'+name,import.meta.url),'utf8');
await db.exec(`
create role anon;create role authenticated;create role service_role;
create schema auth;create schema schools_private;grant usage on schema auth,schools_private to anon,authenticated;
create table auth.users(id uuid primary key,email_confirmed_at timestamptz,banned_until timestamptz,deleted_at timestamptz);
create function auth.uid() returns uuid language sql stable as $$select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid$$;
create type public.school_role as enum ('owner','principal','vice_principal','administrator','receptionist','accountant','hr_manager','teacher','librarian','transport_manager','driver','exam_officer','support_staff','nurse','student','parent');
create table public.school_memberships(school_id uuid,user_id uuid,role public.school_role,active boolean,primary key(school_id,user_id,role));
create function schools_private.has_role(uuid,public.school_role[]) returns boolean language sql stable security definer as $$ select exists(select from public.school_memberships m where school_id=$1 and user_id=auth.uid() and m.role=any($2) and active) $$;
create function schools_private.planning_zone(uuid) returns text language sql stable as $$select 'Asia/Karachi'::text$$;
create table schools_private.teacher_panel_preferences(school_id uuid,teacher_user_id uuid,panels text[],primary key(school_id,teacher_user_id));
`);
await db.exec(source('20261215235100_schools_hr_leave.sql'));
try{await db.exec(source('20261217012500_schools_staff_self_leave.sql'));}catch(error){if(error.code!=='ENOENT')throw error;}
await db.exec(readFileSync(new URL('./staff_self_leave.sql',import.meta.url),'utf8'));
console.log('Staff leave: verified enabled staff self-request, school scope, preserved staff profiles, dates, duplicates and no self approval passed.');
await db.close();
