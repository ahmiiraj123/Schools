-- Extend existing feature configuration for optional operational modules. Existing schools default to enabled.
alter table schools_private.feature_flags
  add column inventory boolean not null default true,
  add column visitors boolean not null default true,
  add column canteen boolean not null default true,
  add column hostel boolean not null default true;
create or replace function schools_private.feature_enabled(p_school_id uuid,p_feature text)
returns boolean language sql stable security definer set search_path='' as $$
 select case p_feature
   when 'library' then coalesce((select f.library from schools_private.feature_flags f where f.school_id=p_school_id),true)
   when 'transport' then coalesce((select f.transport from schools_private.feature_flags f where f.school_id=p_school_id),true)
   when 'inventory' then coalesce((select f.inventory from schools_private.feature_flags f where f.school_id=p_school_id),true)
   when 'visitors' then coalesce((select f.visitors from schools_private.feature_flags f where f.school_id=p_school_id),true)
   when 'canteen' then coalesce((select f.canteen from schools_private.feature_flags f where f.school_id=p_school_id),true)
   when 'hostel' then coalesce((select f.hostel from schools_private.feature_flags f where f.school_id=p_school_id),true)
   else false end
$$;
create or replace function schools_private.read_feature_flags(p_school_id uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
 if auth.uid() is null or not (schools_private.operator() or schools_private.has_role(p_school_id,null)) then
   raise exception 'School access required' using errcode='42501';
 end if;
 if not exists(select 1 from public.schools s where s.id=p_school_id) then
   raise exception 'School missing' using errcode='22023';
 end if;
 return jsonb_build_object('library',schools_private.feature_enabled(p_school_id,'library'),
  'transport',schools_private.feature_enabled(p_school_id,'transport'),
  'inventory',schools_private.feature_enabled(p_school_id,'inventory'),
  'visitors',schools_private.feature_enabled(p_school_id,'visitors'),
  'canteen',schools_private.feature_enabled(p_school_id,'canteen'),
  'hostel',schools_private.feature_enabled(p_school_id,'hostel'));
end $$;
create or replace function schools_private.write_feature_flags(p_school_id uuid,p_features jsonb)
returns jsonb language plpgsql security definer set search_path='' as $$
declare result jsonb;
begin
 if not schools_private.operator() then raise exception 'Platform authorization required' using errcode='42501'; end if;
 if p_features is null or jsonb_typeof(p_features)<>'object' then
   raise exception 'Expected a map of boolean feature flags' using errcode='22023';
 end if;
 if exists(select 1 from jsonb_each(p_features) f where f.key not in ('library','transport','inventory','visitors','canteen','hostel') or jsonb_typeof(f.value)<>'boolean') then
   raise exception 'Unsupported school feature or non-boolean value' using errcode='22023';
 end if;
 perform pg_advisory_xact_lock(hashtextextended('schools.features:'||p_school_id::text,0));
 if not exists(select 1 from public.schools s where s.id=p_school_id) then
   raise exception 'School missing' using errcode='22023';
 end if;
 insert into schools_private.feature_flags as f(school_id,library,transport,inventory,visitors,canteen,hostel)
 values(p_school_id,coalesce((p_features->>'library')::boolean,true),coalesce((p_features->>'transport')::boolean,true),coalesce((p_features->>'inventory')::boolean,true),coalesce((p_features->>'visitors')::boolean,true),coalesce((p_features->>'canteen')::boolean,true),coalesce((p_features->>'hostel')::boolean,true))
 on conflict(school_id) do update set
  library=coalesce((p_features->>'library')::boolean,f.library),
  transport=coalesce((p_features->>'transport')::boolean,f.transport),
  inventory=coalesce((p_features->>'inventory')::boolean,f.inventory),
  visitors=coalesce((p_features->>'visitors')::boolean,f.visitors),
  canteen=coalesce((p_features->>'canteen')::boolean,f.canteen),
  hostel=coalesce((p_features->>'hostel')::boolean,f.hostel)
 returning jsonb_build_object('library',f.library,'transport',f.transport,'inventory',f.inventory,'visitors',f.visitors,'canteen',f.canteen,'hostel',f.hostel) into result;
 perform schools_private.log_write(p_school_id,'school.features.update',p_school_id);
 return result;
end $$;

do $gate$
declare item record;
begin
 for item in select * from (values
  ('school_inventory_items','inventory'),
  ('school_inventory_movements','inventory'),
  ('school_visits','visitors'),
  ('school_canteen_items','canteen'),
  ('school_hostel_rooms','hostel'),
  ('school_hostel_beds','hostel'),
  ('school_hostel_occupancy','hostel')
 ) as mapping(table_name,feature) loop
  execute format('alter table public.%I enable row level security',item.table_name);
  execute format('create policy school_module_enabled on public.%I as restrictive for all to authenticated using (schools_private.feature_enabled(school_id,%L)) with check (schools_private.feature_enabled(school_id,%L))',item.table_name,item.feature,item.feature);
  execute format('create trigger schools_module_gate before insert or update or delete on public.%I for each row execute function schools_private.enforce_feature_write(%L)',item.table_name,item.feature);
 end loop;
end $gate$;
