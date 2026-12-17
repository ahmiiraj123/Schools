import {readFileSync} from 'node:fs';
const {PGlite}=await import(process.env.PGLITE_MODULE||'@electric-sql/pglite');
const db=new PGlite();
await db.exec(`
create role anon;create role authenticated;create role service_role;
create schema auth;create schema schools_private;grant usage on schema auth,schools_private to authenticated;
create table auth.users(id uuid primary key,email text,deleted_at timestamptz,banned_until timestamptz);
create function auth.uid() returns uuid language sql stable as $$select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid$$;
create type public.school_role as enum ('owner','administrator','teacher','student','parent');
create table public.school_memberships(school_id uuid,user_id uuid,role public.school_role,active boolean,primary key(school_id,user_id,role));
create function schools_private.has_role(uuid,public.school_role[]) returns boolean language sql stable security definer as $$
 select exists(select from public.school_memberships where school_id=$1 and user_id=auth.uid() and role=any($2) and active)
$$;
create table public.school_subjects(school_id uuid,id uuid,name text,primary key(school_id,id));
create table public.school_classes(school_id uuid,id uuid,name text,primary key(school_id,id));
create table public.school_teacher_subjects(school_id uuid,class_id uuid,teacher_user_id uuid,subject_id uuid);
create table public.school_staff_directory(school_id uuid,user_id uuid,staff_role public.school_role,display_name text,department text,primary key(school_id,user_id));
`);
await db.exec(readFileSync(new URL('../migrations/20261217014500_schools_teacher_my_profile.sql',import.meta.url),'utf8'));
await db.exec(readFileSync(new URL('../migrations/20261217035000_schools_teacher_professional_profile.sql',import.meta.url),'utf8'));
await db.exec(readFileSync(new URL('teacher_my_profile.sql',import.meta.url),'utf8'));
console.log('Teacher profile: self-only, tenant-private, active role checks, stable identity, validation and clearing passed.');
await db.close();
