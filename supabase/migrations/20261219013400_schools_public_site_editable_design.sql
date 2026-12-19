begin;
-- Draft and publication remain separate; this changes only their allowed content.
create function schools_private.public_site_design_text(value jsonb,max_chars int)
returns text language plpgsql immutable set search_path='' as $$
declare cleaned text;
begin
 if jsonb_typeof(value) is distinct from 'string' then
  raise exception 'Use plain website design text' using errcode='22023';
 end if;
 cleaned:=btrim(value#>>'{}');
 if char_length(cleaned)>max_chars or cleaned~'[<>[:cntrl:]]' then
  raise exception 'Use short plain website design text' using errcode='22023';
 end if;
 return cleaned;
end
$$;
revoke all on function schools_private.public_site_design_text(jsonb,int) from public,anon,authenticated,service_role;

create function schools_private.public_site_design_image(value jsonb,max_length int)
returns jsonb language plpgsql immutable set search_path='' as $$
declare encoded text; alternative text; data bytea;
begin
 if jsonb_typeof(value) is distinct from 'object' or value-ARRAY['jpeg_base64','alt']<>'{}'::jsonb
  or jsonb_typeof(value->'jpeg_base64') is distinct from 'string' then
  raise exception 'Upload a JPEG website image' using errcode='22023';
 end if;
 encoded:=value->>'jpeg_base64';
 if char_length(encoded) not between 8 and max_length or mod(char_length(encoded),4)<>0
  or encoded!~'^[A-Za-z0-9+/]+={0,2}$' then
  raise exception 'Upload a smaller JPEG website image' using errcode='22023';
 end if;
 data:=decode(encoded,'base64');
 if substring(data from 1 for 3)<>decode('ffd8ff','hex') or substring(data from octet_length(data)-1)<>decode('ffd9','hex') then
  raise exception 'Only JPEG website images are accepted' using errcode='22023';
 end if;
 alternative:=schools_private.public_site_design_text(value->'alt',140);
 if alternative='' then raise exception 'Add a short description of the website image' using errcode='22023';end if;
 return jsonb_build_object('jpeg_base64',encoded,'alt',alternative);
end
$$;
revoke all on function schools_private.public_site_design_image(jsonb,int) from public,anon,authenticated,service_role;

create or replace function schools_private.public_site_validate_page(p_page text,p_input jsonb) returns jsonb
language plpgsql immutable set search_path='' as $$
declare
 ok_keys text[]:=schools_private.public_site_section_keys(p_page);
 v_record jsonb;k text;v_text text;v_title text;v_content text;v_preset text;
 v_data jsonb;v_design jsonb;v_part jsonb;v_label text;max_chars int;
 cleaned jsonb:='[]'::jsonb;design jsonb:='{}'::jsonb;
begin
 if ok_keys is null or jsonb_typeof(p_input) is distinct from 'object' or
  p_input-ARRAY['title','content','preset','sections','design']<>'{}'::jsonb or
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
  if jsonb_typeof(v_record) is distinct from 'object' or v_record-ARRAY['key','text','heading','icon']<>'{}'::jsonb or
    jsonb_typeof(v_record->'key') is distinct from 'string' or jsonb_typeof(v_record->'text') is distinct from 'string'
    or not ((v_record->>'key')=any(ok_keys)) then
   raise exception 'Use website sections defined for this page' using errcode='22023';
  end if;
  v_text:=btrim(v_record->>'text');
  if char_length(v_text)>1000 or replace(replace(v_text,chr(10),''),chr(13),'')~'[<>[:cntrl:]]' then
   raise exception 'Use plain text in website sections' using errcode='22023';
  end if;
  if v_record?'heading' then perform schools_private.public_site_design_text(v_record->'heading',100);end if;
  if v_record?'icon' and schools_private.public_site_design_text(v_record->'icon',16)
    not in ('','book','compass','people','building','calendar','briefcase','mail') then
   raise exception 'Choose a supported website section icon' using errcode='22023';
  end if;
 end loop;
 if (select count(distinct value->>'key') from jsonb_array_elements(p_input->'sections'))<>jsonb_array_length(p_input->'sections') then
  raise exception 'Each website section may appear only once' using errcode='22023';
 end if;
 foreach k in array ok_keys loop
  select value into v_record from jsonb_array_elements(p_input->'sections') where value->>'key'=k;
  if not found then continue;end if;
  v_text:=btrim(v_record->>'text');
  v_part:=jsonb_build_object('key',k,'text',v_text);
  if v_record?'heading' then v_part:=v_part||jsonb_build_object('heading',btrim(v_record->>'heading'));end if;
  if v_record?'icon' then v_part:=v_part||jsonb_build_object('icon',btrim(v_record->>'icon'));end if;
  if v_text<>'' or coalesce(v_part->>'heading','')<>'' or coalesce(v_part->>'icon','')<>'' then
   cleaned:=cleaned||jsonb_build_array(v_part);
  end if;
 end loop;

 v_data:=jsonb_build_object('title',v_title,'content',v_content,'preset',v_preset,'sections',cleaned);
 if not(p_input?'design') then return v_data;end if;
 v_design:=p_input->'design';
 if jsonb_typeof(v_design) is distinct from 'object' then
  raise exception 'Invalid website design' using errcode='22023';
 end if;
 for k,v_record in select key,value from jsonb_each(v_design) loop
  max_chars:=case k when 'eyebrow' then 80 when 'navigation_label' then 60
   when 'primary_label' then 60 when 'secondary_label' then 60
   when 'artwork_caption' then 160 when 'brand_mark' then 12 when 'footer_text' then 160
   when 'primary_page' then 12 when 'secondary_page' then 12 when 'artwork' then 8 else null end;
  if k in ('brand_mark','footer_text','logo_image') and p_page<>'home' then
   raise exception 'Edit school website branding on Home' using errcode='22023';
  end if;
  if k in ('hero_image','logo_image') then
   design:=design||jsonb_build_object(k,schools_private.public_site_design_image(v_record,case k when 'hero_image' then 180000 else 48000 end));
  elsif max_chars is not null then
   v_label:=schools_private.public_site_design_text(v_record,max_chars);
   if k in ('primary_page','secondary_page') and v_label<>'' and schools_private.public_site_section_keys(v_label) is null then
    raise exception 'Choose only a page on this school website' using errcode='22023';
   end if;
   if k='artwork' and v_label not in ('dawn','none') then
    raise exception 'Choose a supported website illustration' using errcode='22023';
   end if;
   design:=design||jsonb_build_object(k,v_label);
  else raise exception 'Unsupported website design setting' using errcode='22023';
  end if;
 end loop;
 return v_data||jsonb_build_object('design',design);
end
$$;

-- The anonymous response only draws from this exact school's published snapshot.
create or replace function public.schools_public_site_page(p_slug text,p_page text default 'home') returns jsonb
language sql stable security definer set search_path='' as $$
 select jsonb_build_object('slug',s.slug,'school_name',s.name,'page',p_page,
  'title',d.page->>'title','content',d.page->>'content','preset',d.page->>'preset',
  'sections',coalesce((select jsonb_agg(jsonb_strip_nulls(jsonb_build_object('key',v.value->>'key','text',v.value->>'text',
   'heading',v.value->>'heading','icon',v.value->>'icon')) order by v.ordinality)
   from jsonb_array_elements(d.page->'sections') with ordinality v(value,ordinality)),'[]'::jsonb),
  'design',coalesce(d.page->'design','{}'::jsonb)-ARRAY['brand_mark','footer_text','logo_image'],
  'branding',jsonb_strip_nulls(jsonb_build_object('brand_mark',x.publications->'home'->'design'->'brand_mark',
   'footer_text',x.publications->'home'->'design'->'footer_text','logo_image',x.publications->'home'->'design'->'logo_image')),
  'navigation',coalesce((select jsonb_object_agg(pub.key,
    coalesce(nullif(pub.value->'design'->>'navigation_label',''),initcap(pub.key)))
   from jsonb_each(x.publications) pub where schools_private.public_site_section_keys(pub.key) is not null),'{}'::jsonb),
  'published_at',d.page->>'published_at')
 from public.schools s join schools_private.public_site_settings x on x.school_id=s.id and x.enabled
 cross join lateral (select x.publications->p_page as page) d
 where s.status='active' and s.slug=p_slug and char_length(p_slug)<=80 and p_slug~'^[a-z0-9]+(-[a-z0-9]+)*$'
  and schools_private.public_site_section_keys(p_page) is not null and d.page is not null
  and not exists(select 1 from public.schools z where z.slug=s.slug and z.id<>s.id)
$$;
notify pgrst,'reload schema';
commit;
