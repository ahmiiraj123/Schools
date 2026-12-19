-- Staged school-owned public website settings. Existing public routes are untouched.
create table schools_private.public_site_settings (
 school_id uuid primary key references public.schools(id) on delete cascade,
 enabled boolean not null default false,
 revision integer not null default 0,
 drafts jsonb not null default '{}'::jsonb check (jsonb_typeof(drafts)='object'),
 publications jsonb not null default '{}'::jsonb check (jsonb_typeof(publications)='object')
);
alter table schools_private.public_site_settings enable row level security;
revoke all on table schools_private.public_site_settings from public,anon,authenticated,service_role;

create function schools_private.public_site_section_keys(p_page text) returns text[]
language sql immutable set search_path='' as $$
 select case p_page
  when 'home' then ARRAY['welcome','highlights']
  when 'about' then ARRAY['mission','values']
  when 'branches' then ARRAY['overview','visits']
  when 'admissions' then ARRAY['steps','requirements']
  when 'jobs' then ARRAY['working_here','application_process']
  when 'contact' then ARRAY['enquiries','visiting']
 end
$$;
revoke all on function schools_private.public_site_section_keys(text) from public,anon,authenticated,service_role;

create function schools_private.public_site_default_pages() returns jsonb
language sql immutable set search_path='' as $$
 select jsonb_object_agg(k,jsonb_build_object('title',initcap(k),'content','','preset','sage','sections','[]'::jsonb))
 from unnest(ARRAY['home','about','branches','admissions','jobs','contact']) k
$$;
revoke all on function schools_private.public_site_default_pages() from public,anon,authenticated,service_role;

create function schools_private.public_site_validate_page(p_page text,p_input jsonb) returns jsonb
language plpgsql immutable set search_path='' as $$
declare
 ok_keys text[]:=schools_private.public_site_section_keys(p_page);
 v_record jsonb; k text; v_text text; v_title text; v_content text; v_preset text; cleaned jsonb:='[]'::jsonb;
begin
 if ok_keys is null or jsonb_typeof(p_input) is distinct from 'object' or
  p_input-ARRAY['title','content','preset','sections']<>'{}'::jsonb or
  jsonb_typeof(p_input->'title') is distinct from 'string' or
  jsonb_typeof(p_input->'content') is distinct from 'string' or
  jsonb_typeof(p_input->'preset') is distinct from 'string' or
  jsonb_typeof(p_input->'sections') is distinct from 'array' then
  raise exception 'Invalid website page' using errcode='22023';
 end if;
 v_title:=btrim(p_input->>'title');v_content:=btrim(p_input->>'content');v_preset:=p_input->>'preset';
 if char_length(v_title) not between 1 and 100 or v_title~'[<>[:cntrl:]]' or
  char_length(v_content)>2000 or replace(replace(v_content,chr(10),''),chr(13),'')~'[<>[:cntrl:]]' or
  v_preset not in ('sage','navy','indigo','stone') or jsonb_array_length(p_input->'sections')>cardinality(ok_keys) then
  raise exception 'Use plain text and a supported website color' using errcode='22023';
 end if;
 for v_record in select value from jsonb_array_elements(p_input->'sections') loop
  if jsonb_typeof(v_record) is distinct from 'object' or v_record-ARRAY['key','text']<>'{}'::jsonb or
    jsonb_typeof(v_record->'key') is distinct from 'string' or jsonb_typeof(v_record->'text') is distinct from 'string'
    or not ((v_record->>'key')=any(ok_keys)) then
   raise exception 'Use sections defined for this page' using errcode='22023';
  end if;
  v_text:=btrim(v_record->>'text');
  if char_length(v_text)>1000 or replace(replace(v_text,chr(10),''),chr(13),'')~'[<>[:cntrl:]]' then
   raise exception 'Use plain text in website sections' using errcode='22023';
  end if;
 end loop;
 if (select count(distinct value->>'key') from jsonb_array_elements(p_input->'sections'))<>jsonb_array_length(p_input->'sections') then
  raise exception 'Each section may appear only once' using errcode='22023';
 end if;
 foreach k in array ok_keys loop
  select btrim(value->>'text') into v_text from jsonb_array_elements(p_input->'sections') where value->>'key'=k;
  if coalesce(v_text,'')<>'' then cleaned:=cleaned||jsonb_build_array(jsonb_build_object('key',k,'text',v_text));end if;
 end loop;
 return jsonb_build_object('title',v_title,'content',v_content,'preset',v_preset,'sections',cleaned);
end;
$$;
revoke all on function schools_private.public_site_validate_page(text,jsonb) from public,anon,authenticated,service_role;

create function public.schools_public_site_settings(
 p_school_id uuid,p_action text default 'read',p_page text default null,
 p_input jsonb default '{}'::jsonb,p_revision integer default null
) returns jsonb language plpgsql security definer set search_path='' as $$
declare
 v_slug text; v_settings schools_private.public_site_settings%rowtype; v_changed jsonb;
 v_defaults jsonb:=schools_private.public_site_default_pages();
begin
 if not coalesce(schools_private.has_role(p_school_id,ARRAY['owner']::public.school_role[]),false) then
  raise exception 'Public website settings unavailable' using errcode='42501';
 end if;
 select s.slug into v_slug from public.schools s
 where s.id=p_school_id and s.status='active' and s.slug~'^[a-z0-9]+(-[a-z0-9]+)*$' and char_length(s.slug)<=80
  and not exists(select 1 from public.schools x where x.slug=s.slug and x.id<>s.id);
 if v_slug is null then raise exception 'An active school with a unique website address is required' using errcode='42501';end if;
 if p_action='read' then
  select * into v_settings from schools_private.public_site_settings x where x.school_id=p_school_id;
 else
  if p_action is null or p_action not in ('save','publish','enable','disable') then raise exception 'Invalid website action' using errcode='22023';end if;
  if p_action in ('save','publish') and schools_private.public_site_section_keys(p_page) is null then raise exception 'Invalid website page' using errcode='22023';end if;
  if p_action='save' then v_changed:=schools_private.public_site_validate_page(p_page,p_input);end if;
  insert into schools_private.public_site_settings(school_id) values(p_school_id) on conflict(school_id) do nothing;
  select * into strict v_settings from schools_private.public_site_settings x where x.school_id=p_school_id for update;
  if p_revision is distinct from v_settings.revision then
   raise exception 'Website settings changed. Reload and try again' using errcode='40001';
  end if;
  case p_action
   when 'save' then v_settings.drafts:=jsonb_set(v_settings.drafts,ARRAY[p_page],v_changed,true);
   when 'publish' then
    v_changed:=schools_private.public_site_validate_page(p_page,coalesce(v_settings.drafts->p_page,v_defaults->p_page));
    v_settings.publications:=jsonb_set(v_settings.publications,ARRAY[p_page],
     v_changed||jsonb_build_object('published_at',statement_timestamp()),true);
   when 'enable' then
    if not (v_settings.publications ?& ARRAY['home','about','branches','admissions','jobs','contact']) then
     raise exception 'Publish all six pages before enabling the public website' using errcode='22023';
    end if;
    v_settings.enabled:=true;
   when 'disable' then v_settings.enabled:=false;
  end case;
  update schools_private.public_site_settings x set enabled=v_settings.enabled,drafts=v_settings.drafts,
   publications=v_settings.publications,revision=x.revision+1 where x.school_id=p_school_id returning * into v_settings;
 end if;
 return jsonb_build_object('enabled',coalesce(v_settings.enabled,false),'slug',v_slug,
  'revision',coalesce(v_settings.revision,0),'draft',v_defaults||coalesce(v_settings.drafts,'{}'::jsonb),
  'published',coalesce(v_settings.publications,'{}'::jsonb));
end;
$$;
revoke all on function public.schools_public_site_settings(uuid,text,text,jsonb,integer) from public,anon,authenticated,service_role;
grant execute on function public.schools_public_site_settings(uuid,text,text,jsonb,integer) to authenticated;

create function public.schools_public_site_page(p_slug text,p_page text default 'home') returns jsonb
language sql stable security definer set search_path='' as $$
 select jsonb_build_object('slug',s.slug,'school_name',s.name,'page',p_page,
  'title',d.page->>'title','content',d.page->>'content','preset',d.page->>'preset',
  'sections',coalesce((select jsonb_agg(jsonb_build_object('key',v.value->>'key','text',v.value->>'text') order by v.ordinality)
   from jsonb_array_elements(d.page->'sections') with ordinality v(value,ordinality)),'[]'::jsonb),
  'published_at',d.page->>'published_at')
 from public.schools s join schools_private.public_site_settings x on x.school_id=s.id and x.enabled
 cross join lateral (select x.publications->p_page as page) d
 where s.status='active' and s.slug=p_slug and char_length(p_slug)<=80 and p_slug~'^[a-z0-9]+(-[a-z0-9]+)*$'
  and schools_private.public_site_section_keys(p_page) is not null and d.page is not null
  and not exists(select 1 from public.schools z where z.slug=s.slug and z.id<>s.id)
$$;
revoke all on function public.schools_public_site_page(text,text) from public,anon,authenticated,service_role;
grant execute on function public.schools_public_site_page(text,text) to anon,authenticated;
