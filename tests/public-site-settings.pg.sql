\set ON_ERROR_STOP on
create role anon;
create role authenticated;
create role service_role;
create schema schools_private;
create type public.school_role as enum ('owner','administrator');
create table public.schools(id uuid primary key,slug text,name text,status text);
create function schools_private.has_role(t uuid,roles public.school_role[]) returns boolean language sql stable as $$
 select 'owner'=any(roles) and current_setting('test.owner_school',true)=t::text
$$;
\ir ../supabase/migrations/20261219004000_schools_public_site_settings.sql
insert into public.schools values ('10000000-0000-0000-0000-000000000001','first-school','First School','active'),
 ('10000000-0000-0000-0000-000000000002','other-school','Other School','active');
set test.owner_school='10000000-0000-0000-0000-000000000001';
set role authenticated;
do $$
declare
 t uuid:='10000000-0000-0000-0000-000000000001'; s jsonb; p text;
 html jsonb:='{"title":"<script>unsafe</script>","content":"","preset":"sage","sections":[]}';
 safe jsonb:='{"title":"About our school","content":"Our published story","preset":"navy","sections":[{"key":"values","text":"Respect"},{"key":"mission","text":"Support learning"}]}';
 other jsonb:='{"title":"Private draft title","content":"Not public yet","preset":"stone","sections":[]}';
begin
 s:=public.schools_public_site_settings(t);
 if s->>'enabled' is distinct from 'false' or (select count(*) from jsonb_object_keys(s->'draft'))<>6 then raise exception 'Incorrect initial state';end if;
 begin
  perform public.schools_public_site_settings('10000000-0000-0000-0000-000000000002');
  raise exception 'Cross-school read granted';
 exception when insufficient_privilege then null;
 end;
 begin
  perform public.schools_public_site_settings(t,'save','about',html,0);
  raise exception 'HTML accepted';
 exception when invalid_parameter_value then null;
 end;
 begin
  perform public.schools_public_site_settings(t,'save','new-page',safe,0);
  raise exception 'New page accepted';
 exception when invalid_parameter_value then null;
 end;
 begin
  perform public.schools_public_site_settings(t,'enable',null,'{}',0);
  raise exception 'Incomplete website enabled';
 exception when invalid_parameter_value then null;
 end;
 s:=public.schools_public_site_settings(t,'save','about',safe,0);
 if s->'published' is distinct from '{}'::jsonb then raise exception 'Save leaks draft';end if;
 begin
  perform public.schools_public_site_settings(t,'publish','about','{}',0);
  raise exception 'Stale publish accepted';
 exception when serialization_failure then null;
 end;
 s:=public.schools_public_site_settings(t,'publish','about','{}',(s->>'revision')::int);
 foreach p in array ARRAY['home','branches','admissions','jobs','contact'] loop
  s:=public.schools_public_site_settings(t,'publish',p,'{}',(s->>'revision')::int);
 end loop;
 if public.schools_public_site_page('first-school','about') is not null then raise exception 'Disabled site visible';end if;
 s:=public.schools_public_site_settings(t,'enable',null,'{}',(s->>'revision')::int);
 s:=public.schools_public_site_settings(t,'save','about',other,(s->>'revision')::int);
 s:=public.schools_public_site_settings(t,'save','home',other,(s->>'revision')::int);
 s:=public.schools_public_site_settings(t,'publish','home','{}',(s->>'revision')::int);
end;
$$;
reset role;
set role anon;
do $$
declare data jsonb;
begin
 data:=public.schools_public_site_page('first-school','about');
 if data->>'title' is distinct from 'About our school' or data->>'preset' is distinct from 'navy'
  or data->'sections'->0->>'key' is distinct from 'mission'
  or (select count(*) from jsonb_object_keys(data))<>8
  or not (data ?& ARRAY['slug','school_name','page','title','content','preset','sections','published_at']) then raise exception 'Incorrect public snapshot';end if;
 if public.schools_public_site_page('first-school','home')->>'title' is distinct from 'Private draft title'
  or public.schools_public_site_page('other-school','home') is not null
  or public.schools_public_site_page('first-school','new') is not null then raise exception 'Public route scope wrong';end if;
 if has_function_privilege(current_user,'public.schools_public_site_settings(uuid,text,text,jsonb,integer)','EXECUTE') then raise exception 'Anonymous editor permission';end if;
end;
$$;
reset role;
update public.schools set status='inactive' where slug='first-school';
do $$begin
 if public.schools_public_site_page('first-school','home') is not null then raise exception 'Inactive school exposed';end if;
end$$;
update public.schools set status='active' where slug='first-school';
set role authenticated;
do $$
declare t uuid:='10000000-0000-0000-0000-000000000001'; s jsonb:=public.schools_public_site_settings(t);
begin
 s:=public.schools_public_site_settings(t,'disable',null,'{}',(s->>'revision')::int);
 if public.schools_public_site_page('first-school','home') is not null or s->'published'->'about'->>'title' is distinct from 'About our school' then
  raise exception 'Disable failed to hide site or destroyed publication';
 end if;
end;
$$;
