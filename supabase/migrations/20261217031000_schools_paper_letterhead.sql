begin;
-- Brand defaults are private per school. No existing paper or school settings rows are changed.
create function schools_private.valid_paper_logo(value text) returns boolean
language plpgsql immutable strict set search_path='' as $$
declare image bytea; encoded text; image_size integer; i integer; marker integer; segment integer; width numeric; height numeric;
begin
 if value='' then return true; end if;
 if char_length(value)>65536 or value !~ '^data:image/(png|jpeg);base64,[A-Za-z0-9+/]+=*$' then return false; end if;
 encoded:=split_part(value,',',2);
 begin
  image:=decode(encoded,'base64');
 exception when invalid_parameter_value or data_exception then return false;
 end;
 if replace(encode(image,'base64'),chr(10),'') is distinct from encoded then return false; end if;
 image_size:=octet_length(image);
 if value like 'data:image/png;%' then
  if image_size<45 or substring(image from 1 for 16)<>decode('89504e470d0a1a0a0000000d49484452','hex')
   or substring(image from image_size-11 for 12)<>decode('0000000049454e44ae426082','hex') then return false; end if;
  width:=get_byte(image,16)*16777216::numeric+get_byte(image,17)*65536+get_byte(image,18)*256+get_byte(image,19);
  height:=get_byte(image,20)*16777216::numeric+get_byte(image,21)*65536+get_byte(image,22)*256+get_byte(image,23);
  return width between 1 and 2048 and height between 1 and 2048;
 end if;
 if image_size<12 or substring(image from 1 for 3)<>decode('ffd8ff','hex')
  or substring(image from image_size-1 for 2)<>decode('ffd9','hex') then return false; end if;
 -- Find a common JPEG size marker before the image scan starts.
 i:=2;
 while i+3<image_size loop
  if get_byte(image,i)<>255 then return false;end if;
  i:=i+1;
  while i<image_size and get_byte(image,i)=255 loop i:=i+1; end loop;
  if i+2>=image_size then return false;end if;
  marker:=get_byte(image,i);i:=i+1;
  if marker in (0,216,217,218) then return false; end if;
  segment:=get_byte(image,i)*256+get_byte(image,i+1);
  if segment<2 or i+segment>image_size then return false;end if;
  if marker in (192,193,194) then
   if segment<8 or get_byte(image,i+2)<>8 then return false;end if;
   height:=get_byte(image,i+3)*256+get_byte(image,i+4);
   width:=get_byte(image,i+5)*256+get_byte(image,i+6);
   return width between 1 and 2048 and height between 1 and 2048;
  end if;
  i:=i+segment;
 end loop;
 return false;
end $$;

create table schools_private.paper_letterheads(
 school_id uuid primary key references public.schools(id) on delete cascade,
 logo text not null default '' check (schools_private.valid_paper_logo(logo)),
 address text not null default '' check (char_length(address)<=500),
 phone text not null default '' check (char_length(phone)<=60 and phone !~ '[[:cntrl:]]'),
 email text not null default '' check (char_length(email)<=254 and email !~ '[[:cntrl:]]'),
 updated_at timestamptz not null default clock_timestamp()
);
alter table schools_private.paper_letterheads enable row level security;
revoke all on schools_private.paper_letterheads from public,anon,authenticated,service_role;

create function schools_private.paper_letterhead_action(p_school_id uuid,p_action text,p_input jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare entry schools_private.paper_letterheads%rowtype; logo_value text; address_value text; phone_value text; email_value text; revision timestamptz;
begin
 if auth.uid() is null or not coalesce(schools_private.has_role(p_school_id,array['owner']::public.school_role[]),false) then
  raise exception 'Owner paper access required' using errcode='42501';
 end if;
 if p_action='read' then
  select * into entry from schools_private.paper_letterheads l where l.school_id=p_school_id;
  if not found then return jsonb_build_object('logo','','address','','phone','','email','','updated_at',null);end if;
 elsif p_action='save' then
  if jsonb_typeof(p_input) is distinct from 'object' or
    not (p_input ?& array['logo','address','phone','email','updated_at']) or
    p_input-array['logo','address','phone','email','updated_at']<>'{}'::jsonb or
    jsonb_typeof(p_input->'logo') is distinct from 'string' or jsonb_typeof(p_input->'address') is distinct from 'string' or
    jsonb_typeof(p_input->'phone') is distinct from 'string' or jsonb_typeof(p_input->'email') is distinct from 'string' or
    jsonb_typeof(p_input->'updated_at') not in ('string','null') then
   raise exception 'Invalid letterhead fields' using errcode='22023';
  end if;
  logo_value:=p_input->>'logo';
  address_value:=btrim(replace(p_input->>'address',chr(13),''));
  phone_value:=btrim(p_input->>'phone');email_value:=btrim(p_input->>'email');
  if not schools_private.valid_paper_logo(logo_value) or
   char_length(address_value)>500 or replace(address_value,chr(10),'') ~ '[[:cntrl:]]' or
   char_length(phone_value)>60 or phone_value ~ '[[:cntrl:]]' or
   char_length(email_value)>254 or (email_value<>'' and email_value !~ '^[^[:space:][:cntrl:]@]+@[^[:space:][:cntrl:]@]+$') then
   raise exception 'Invalid letterhead contact or image' using errcode='22023';
  end if;
  if p_input->>'updated_at' is not null then
   if p_input->>'updated_at' !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}(\.[0-9]{1,6})?(Z|[+-][0-9]{2}:[0-9]{2})$' then
    raise exception 'Invalid letterhead revision' using errcode='22023';
   end if;
   begin revision:=(p_input->>'updated_at')::timestamptz;
   exception when data_exception then raise exception 'Invalid letterhead revision' using errcode='22023';end;
  end if;
  if revision is null then
   insert into schools_private.paper_letterheads(school_id,logo,address,phone,email)
   values(p_school_id,logo_value,address_value,phone_value,email_value) on conflict(school_id) do nothing returning * into entry;
  else
   update schools_private.paper_letterheads l
   set logo=logo_value,address=address_value,phone=phone_value,email=email_value,
       updated_at=greatest(clock_timestamp(),l.updated_at+interval '1 microsecond')
   where l.school_id=p_school_id and l.updated_at=revision returning * into entry;
  end if;
  if not found then raise exception 'Letterhead changed; reload before saving' using errcode='40001';end if;
  perform schools_private.log_write(p_school_id,'paper_letterhead.saved',p_school_id);
 else
  raise exception 'Unsupported letterhead action' using errcode='22023';
 end if;
 return jsonb_build_object('logo',entry.logo,'address',entry.address,'phone',entry.phone,'email',entry.email,'updated_at',entry.updated_at);
end $$;

create function public.schools_paper_letterhead(p_school_id uuid,p_action text default 'read',p_input jsonb default '{}') returns jsonb
language sql security invoker set search_path='' as $$
 select schools_private.paper_letterhead_action(p_school_id,p_action,p_input)
$$;
revoke all on function schools_private.valid_paper_logo(text),
 schools_private.paper_letterhead_action(uuid,text,jsonb),public.schools_paper_letterhead(uuid,text,jsonb) from public,anon,authenticated,service_role;
grant execute on function schools_private.paper_letterhead_action(uuid,text,jsonb),public.schools_paper_letterhead(uuid,text,jsonb) to authenticated;
notify pgrst,'reload schema';
commit;
