-- Additive, backward compatible. Only Library and Transport are configurable.
create table schools_private.feature_flags (
 school_id uuid primary key references public.schools(id) on delete cascade,
 library boolean not null default true,
 transport boolean not null default true
);
alter table schools_private.feature_flags enable row level security;
revoke all on table schools_private.feature_flags from public, anon, authenticated;
create function schools_private.feature_enabled(p_school_id uuid,p_feature text)
returns boolean language sql stable security definer set search_path='' as $$
 select case p_feature
   when 'library' then coalesce((select f.library from schools_private.feature_flags f where f.school_id=p_school_id),true)
   when 'transport' then coalesce((select f.transport from schools_private.feature_flags f where f.school_id=p_school_id),true)
   else false end
$$;
create function schools_private.read_feature_flags(p_school_id uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
 if auth.uid() is null or not (schools_private.operator() or schools_private.has_role(p_school_id,null)) then
   raise exception 'School access required' using errcode='42501';
 end if;
 if not exists(select 1 from public.schools s where s.id=p_school_id) then
   raise exception 'School missing' using errcode='22023';
 end if;
 return jsonb_build_object('library',schools_private.feature_enabled(p_school_id,'library'),
                           'transport',schools_private.feature_enabled(p_school_id,'transport'));
end $$;
create function schools_private.write_feature_flags(p_school_id uuid,p_features jsonb)
returns jsonb language plpgsql security definer set search_path='' as $$
declare result jsonb;
begin
 if not schools_private.operator() then raise exception 'Platform authorization required' using errcode='42501'; end if;
 if p_features is null or jsonb_typeof(p_features)<>'object' then
   raise exception 'Expected a map of boolean feature flags' using errcode='22023';
 end if;
 if exists(select 1 from jsonb_each(p_features) f where f.key not in ('library','transport') or jsonb_typeof(f.value)<>'boolean') then
   raise exception 'Unsupported school feature or non-boolean value' using errcode='22023';
 end if;
 perform pg_advisory_xact_lock(hashtextextended('schools.features:'||p_school_id::text,0));
 if not exists(select 1 from public.schools s where s.id=p_school_id) then
   raise exception 'School missing' using errcode='22023';
 end if;
 insert into schools_private.feature_flags as f(school_id,library,transport)
 values(p_school_id,coalesce((p_features->>'library')::boolean,true), coalesce((p_features->>'transport')::boolean,true))
 on conflict(school_id) do update set
  library=coalesce((p_features->>'library')::boolean,f.library),
  transport=coalesce((p_features->>'transport')::boolean,f.transport)
 returning jsonb_build_object('library',library,'transport',transport) into result;
 perform schools_private.log_write(p_school_id,'school.features.update',p_school_id);
 return result;
end $$;
create function public.schools_feature_flags(p_school_id uuid)
returns jsonb language sql stable set search_path='' as $$
 select schools_private.read_feature_flags(p_school_id)
$$;
create function public.schools_set_feature_flags(p_school_id uuid,p_features jsonb)
returns jsonb language sql set search_path='' as $$
 select schools_private.write_feature_flags(p_school_id,p_features)
$$;
create function public.schools_create_school_with_features(
 p_name text,p_slug text,p_owner_user_id uuid,p_branch_name text,p_features jsonb)
returns uuid language plpgsql set search_path='' as $$
declare sid uuid;
begin
 sid:=public.schools_create_school(p_name,p_slug,p_owner_user_id,p_branch_name);
 perform schools_private.write_feature_flags(sid,p_features);
 return sid;
end $$;

-- Restrictive RLS cannot grant access existing policies deny. The write trigger
-- also gates SECURITY DEFINER operations, including attempts already in flight.
create function schools_private.enforce_feature_write()
returns trigger language plpgsql security definer set search_path='' as $$
declare sid uuid;
begin
 sid := case when TG_OP='DELETE' then old.school_id else new.school_id end;
 if TG_OP='UPDATE' and old.school_id is distinct from new.school_id then
   raise exception 'Module record cannot change schools' using errcode='42501';
 end if;
 perform pg_advisory_xact_lock(hashtextextended('schools.features:'||sid::text,0));
 if not schools_private.feature_enabled(sid,TG_ARGV[0]) then
   raise exception 'This school module is disabled' using errcode='42501';
 end if;
 if TG_OP='DELETE' then return old; end if;
 return new;
end $$;

do $gate$
declare tab text; module text;
begin
 foreach tab in array array['school_library_titles','school_library_copies','school_library_loans',
 'school_transport_routes','school_transport_stops','school_transport_allocations'] loop
   module := case when tab like 'school_library_%' then 'library' else 'transport' end;
   execute format('alter table public.%I enable row level security',tab);
   execute format('create policy school_module_enabled on public.%I as restrictive for all to authenticated
     using (schools_private.feature_enabled(school_id,%L)) with check (schools_private.feature_enabled(school_id,%L))',
     tab,module,module);
   execute format('create trigger schools_module_gate before insert or update or delete on public.%I
                   for each row execute function schools_private.enforce_feature_write(%L)',tab,module);
 end loop;
end $gate$;

revoke all on function schools_private.feature_enabled(uuid,text),schools_private.enforce_feature_write(),
 schools_private.read_feature_flags(uuid),schools_private.write_feature_flags(uuid,jsonb),
 public.schools_feature_flags(uuid),public.schools_set_feature_flags(uuid,jsonb),
 public.schools_create_school_with_features(text,text,uuid,text,jsonb) from public,anon,authenticated;
grant execute on function schools_private.feature_enabled(uuid,text) to authenticated;
grant execute on function schools_private.read_feature_flags(uuid),schools_private.write_feature_flags(uuid,jsonb),
 public.schools_feature_flags(uuid),public.schools_set_feature_flags(uuid,jsonb),
 public.schools_create_school_with_features(text,text,uuid,text,jsonb) to authenticated;

-- Guard helper paths that read module data or authorize privileged operations.
CREATE OR REPLACE FUNCTION schools_private.directory_choices(t uuid, purpose text, term text, max_rows integer, page_offset integer)
 RETURNS TABLE(id uuid, display_name text)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare roles public.school_role[];
begin
  if purpose in ('library','transport') and not schools_private.feature_enabled(t,purpose) then
    raise exception 'This school module is disabled' using errcode='42501';
  end if;
  roles := case purpose
    when 'finance' then array['owner','administrator','accountant']::public.school_role[]
    when 'library' then array['owner','administrator','principal','librarian']::public.school_role[]
    when 'transport' then array['owner','administrator','principal','transport_manager']::public.school_role[]
    else null end;
  if auth.uid() is null or roles is null or not schools_private.has_role(t,roles) then
    raise exception 'Directory access not authorized' using errcode='42501';
  end if;
  if length(coalesce(term,'')) > 100 or coalesce(page_offset,0) not between 0 and 100000 then
    raise exception 'Invalid directory request' using errcode='22023';
  end if;
  return query
    select s.id,s.display_name from public.school_students s
    where s.school_id=t and
      (nullif(btrim(term),'') is null or strpos(lower(s.display_name),lower(btrim(term)))>0 or s.student_number=btrim(term))
    order by s.display_name,s.id
    limit greatest(1,least(coalesce(max_rows,50),100)) offset coalesce(page_offset,0);
end $function$;
CREATE OR REPLACE FUNCTION schools_private.library_staff(p_school_id uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
 select schools_private.feature_enabled(p_school_id,'library') and schools_private.has_role(p_school_id,array['owner','administrator','principal','librarian']::public.school_role[])
 $function$;
CREATE OR REPLACE FUNCTION schools_private.transport_staff(p_school uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
 select schools_private.feature_enabled(p_school,'transport') and schools_private.has_role(p_school,array['owner','administrator','principal','transport_manager']::public.school_role[])
 $function$;
CREATE OR REPLACE FUNCTION schools_private.transport_driver(p_school uuid, p_route uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
 select schools_private.feature_enabled(p_school,'transport') and schools_private.has_role(p_school,array['driver']::public.school_role[]) and exists(
 select 1 from public.school_transport_routes r where r.school_id=p_school and r.id=p_route and r.driver_user_id=(select auth.uid()))
 $function$;
CREATE OR REPLACE FUNCTION schools_private.transport_family_route(p_school uuid, p_route uuid, p_stop uuid DEFAULT NULL::uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
 select schools_private.feature_enabled(p_school,'transport') and exists(select 1 from public.school_transport_allocations a
 where a.school_id=p_school and a.route_id=p_route and (p_stop is null or a.stop_id=p_stop)
 and schools_private.transport_child(p_school,a.student_id))
 $function$;
