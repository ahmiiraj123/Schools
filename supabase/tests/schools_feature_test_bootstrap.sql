-- Disposable Postgres only; selected schema shapes, exact RPC dependencies copied from schema definitions.
create role anon;
create role authenticated;
create schema auth;
create schema schools_private;
create table auth.users(id uuid primary key,email text,aud text,role text);
create function auth.jwt() returns jsonb language sql stable as $$ select coalesce(nullif(current_setting('request.jwt.claims',true),'')::jsonb,'{}') $$;
create function auth.uid() returns uuid language sql stable as $$ select (auth.jwt()->>'sub')::uuid $$;
create type public.school_role as enum ('owner','administrator','principal','librarian','transport_manager','accountant','driver','student','parent');
create table public.schools(id uuid primary key default gen_random_uuid(),name text not null,slug text not null unique,status text not null default 'pending');
create table public.school_branches(id uuid primary key default gen_random_uuid(),school_id uuid not null references public.schools(id),name text not null);
create table public.school_memberships(school_id uuid not null references public.schools(id),user_id uuid not null references auth.users(id),role public.school_role not null,active boolean not null,primary key(school_id,user_id,role));
create table schools_private.platform_operators(user_id uuid primary key references auth.users(id));
create table schools_private.audit_log(school_id uuid,actor_id uuid,action text,target_id uuid);
create table public.school_students(id uuid primary key,school_id uuid,user_id uuid,display_name text,student_number text);
create table public.school_library_titles(id uuid primary key default gen_random_uuid(),school_id uuid not null references public.schools(id),title text not null,author text,isbn text,archived boolean not null default false);
create table public.school_library_copies(id uuid primary key default gen_random_uuid(),school_id uuid not null references public.schools(id));
create table public.school_library_loans(id uuid primary key default gen_random_uuid(),school_id uuid not null references public.schools(id));
create table public.school_transport_routes(id uuid primary key default gen_random_uuid(),school_id uuid not null references public.schools(id),name text not null,vehicle_label text not null,capacity integer not null,driver_user_id uuid);
create table public.school_transport_stops(id uuid primary key default gen_random_uuid(),school_id uuid not null references public.schools(id));
create table public.school_transport_allocations(school_id uuid not null references public.schools(id),route_id uuid,stop_id uuid,student_id uuid);
create function schools_private.transport_child(p_school uuid,p_student uuid) returns boolean language sql stable as $$ select false $$;
grant usage on schema auth,schools_private to authenticated;
grant select on public.school_library_titles,public.school_transport_routes to authenticated;

CREATE OR REPLACE FUNCTION schools_private.operator()
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
 select coalesce(auth.jwt()->>'aal','')='aal2' and exists(select 1 from schools_private.platform_operators where user_id=auth.uid());
$function$;

CREATE OR REPLACE FUNCTION schools_private.log_write(t uuid, a text, target uuid)
 RETURNS void
 LANGUAGE sql
 SET search_path TO ''
AS $function$
 insert into schools_private.audit_log(school_id,actor_id,action,target_id) values(t,auth.uid(),a,target);
$function$;

CREATE OR REPLACE FUNCTION schools_private.has_role(tenant uuid, roles school_role[] DEFAULT NULL::school_role[])
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$ select exists(select 1 from public.school_memberships m join public.schools s on s.id=m.school_id
 where m.school_id=tenant and m.user_id=(select auth.uid()) and m.active and s.status='active' and (roles is null or m.role=any(roles))); $function$;

CREATE OR REPLACE FUNCTION schools_private.write_create_school(p_name text, p_slug text, p_owner_user_id uuid, p_branch_name text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  t uuid;
begin
  if not schools_private.operator() then
    raise exception 'Platform authorization required' using errcode='42501';
  end if;
  if p_name is null or char_length(trim(p_name)) not between 1 and 100
     or p_branch_name is null or char_length(trim(p_branch_name)) not between 1 and 100
     or p_slug is null or lower(trim(p_slug)) !~ '^[a-z0-9][a-z0-9-]{1,62}$' then
    raise exception 'A school name, identifier and first branch are required' using errcode='22023';
  end if;
  insert into public.schools(name,slug,status)
    values (trim(p_name),lower(trim(p_slug)),'pending') returning id into t;
  insert into public.school_branches(school_id,name) values(t,trim(p_branch_name));
  if p_owner_user_id is not null then
    insert into public.school_memberships(school_id,user_id,role,active)
      values(t,p_owner_user_id,'owner',true);
  end if;
  perform schools_private.log_write(t,'school.create',t);
  return t;
end;
$function$;

CREATE OR REPLACE FUNCTION schools_private.write_set_status(p_school_id uuid, p_status text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
 if not schools_private.operator() then raise exception 'Platform authorization required' using errcode='42501'; end if;
 update public.schools set status=p_status where id=p_school_id and status is distinct from p_status;
 if not found then raise exception 'School missing or status unchanged'; end if;
 perform schools_private.log_write(p_school_id,'school.status.'||p_status,p_school_id); end;
$function$;

CREATE OR REPLACE FUNCTION schools_private.library_staff(p_school_id uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
 select schools_private.has_role(p_school_id,array['owner','administrator','principal','librarian']::public.school_role[])
 $function$;

CREATE OR REPLACE FUNCTION schools_private.schools_library_add_title(p_school_id uuid, p_title text, p_author text, p_isbn text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare result uuid;
begin
 if (select auth.uid()) is null or not schools_private.library_staff(p_school_id) then raise exception 'Library access denied' using errcode='42501'; end if;
 insert into public.school_library_titles(school_id,title,author,isbn) values(p_school_id,btrim(p_title),nullif(btrim(p_author),''),nullif(btrim(p_isbn),'')) returning id into result;
 return result;
end;
$function$;

CREATE OR REPLACE FUNCTION public.schools_library_add_title(p_school_id uuid, p_title text, p_author text, p_isbn text)
 RETURNS uuid
 LANGUAGE sql
 SET search_path TO ''
AS $function$
select schools_private.schools_library_add_title($1,$2,$3,$4);
$function$;

CREATE OR REPLACE FUNCTION public.schools_create_school(p_name text, p_slug text, p_owner_user_id uuid, p_branch_name text)
 RETURNS uuid
 LANGUAGE sql
 SET search_path TO ''
AS $function$
 select schools_private.write_create_school(p_name,p_slug,p_owner_user_id,p_branch_name);
$function$;

CREATE OR REPLACE FUNCTION public.schools_set_status(p_school_id uuid, p_status text)
 RETURNS void
 LANGUAGE sql
 SET search_path TO ''
AS $function$
 select schools_private.write_set_status(p_school_id,p_status);
$function$;
create policy fixture_library_member on public.school_library_titles for select to authenticated using(schools_private.has_role(school_id,null));
create policy fixture_transport_member on public.school_transport_routes for select to authenticated using(schools_private.has_role(school_id,null));
