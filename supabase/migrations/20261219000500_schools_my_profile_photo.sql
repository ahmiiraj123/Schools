-- Profile photos are private to the authenticated account and school.
-- A public RPC is the only access path; no Storage bucket or public image URLs.
create table schools_private.profile_photos (
 school_id uuid not null references public.schools(id) on delete cascade,
 user_id uuid not null references auth.users(id) on delete cascade,
 jpeg bytea not null check (octet_length(jpeg) between 20 and 65536),
 primary key (school_id,user_id)
);
alter table schools_private.profile_photos enable row level security;
revoke all on table schools_private.profile_photos from public,anon,authenticated;

-- Treat even an authenticated upload as untrusted. Size, markers, frame and
-- dimensions are checked; full image encoding is performed by the client.
create function schools_private.profile_photo_has_jpeg_frame(bytes bytea)
returns boolean language plpgsql immutable strict set search_path='' as $$
declare
 size int := octet_length(bytes);
 pos int := 2;
 marker int;
 segment_len int;
 width int;
 height int;
 components int;
 have_frame boolean := false;
begin
 if size<20 or size>65536 then return false; end if;
 if get_byte(bytes,0)<>255 or get_byte(bytes,1)<>216
  or get_byte(bytes,size-2)<>255 or get_byte(bytes,size-1)<>217 then
  return false;
 end if;
 -- A browser-normalized JPEG has a short header. Bound the parsing work.
 for idx in 1..256 loop
  if pos>=size-2 or get_byte(bytes,pos)<>255 then return false; end if;
  pos:=pos+1;
  while pos<size-2 and get_byte(bytes,pos)=255 loop pos:=pos+1; end loop;
  if pos+2>=size-2 then return false; end if;
  marker:=get_byte(bytes,pos);
  pos:=pos+1;
  if marker<192 or marker in(216,217) or marker between 208 and 215 then return false; end if;
  segment_len:=get_byte(bytes,pos)*256+get_byte(bytes,pos+1);
  if segment_len<2 or pos+segment_len>=size-2 then return false; end if;
  if marker in(192,193,194) then
   if have_frame or segment_len<11 or get_byte(bytes,pos+2)<>8 then return false; end if;
   height:=get_byte(bytes,pos+3)*256+get_byte(bytes,pos+4);
   width:=get_byte(bytes,pos+5)*256+get_byte(bytes,pos+6);
   components:=get_byte(bytes,pos+7);
   if width not between 1 and 512 or height not between 1 and 512
     or components not in(1,3) or segment_len<>8+3*components then return false; end if;
   have_frame:=true;
  elsif marker=218 then
   return have_frame and segment_len>=8;
  elsif marker in(195,197,198,199,201,202,203,205,206,207) then
   return false; -- Other frame types aren't accepted as profile photos.
  end if;
  pos:=pos+segment_len;
 end loop;
 return false;
end $$;
revoke all on function schools_private.profile_photo_has_jpeg_frame(bytea) from public,anon,authenticated;

create function public.schools_my_profile_photo(
 p_school_id uuid,
 p_action text default 'read',
 p_jpeg_base64 text default null
) returns jsonb language plpgsql security definer set search_path='' as $$
declare
 actor uuid := auth.uid();
 photo_bytes bytea;
 canonical text;
begin
 if actor is null or not schools_private.has_role(p_school_id,null) then
  raise exception 'Active school access is required.' using errcode='42501';
 end if;
 if p_action is null or p_action not in ('read','save','remove')
  or (p_action<>'save' and p_jpeg_base64 is not null) then
  raise exception 'Invalid profile photo action.' using errcode='22023';
 end if;
 if p_action='save' then
  if p_jpeg_base64 is null or octet_length(p_jpeg_base64) not between 28 and 87384
    or length(p_jpeg_base64)%4<>0 or p_jpeg_base64 !~ '^[A-Za-z0-9+/]+={0,2}$' then
   raise exception 'Upload a small JPEG profile photo.' using errcode='22023';
  end if;
  photo_bytes:=decode(p_jpeg_base64,'base64');
  canonical:=replace(encode(photo_bytes,'base64'),chr(10),'');
  if canonical<>p_jpeg_base64 or not schools_private.profile_photo_has_jpeg_frame(photo_bytes) then
   raise exception 'Upload a valid JPEG up to 512 × 512 pixels and 64 KiB.' using errcode='22023';
  end if;
  insert into schools_private.profile_photos (school_id,user_id,jpeg)
  values (p_school_id,actor,photo_bytes)
  on conflict (school_id,user_id) do update set jpeg=excluded.jpeg
  where profile_photos.jpeg is distinct from excluded.jpeg;
 elsif p_action='remove' then
  delete from schools_private.profile_photos where school_id=p_school_id and user_id=actor;
 else
  select replace(encode(jpeg,'base64'),chr(10),'') into canonical
  from schools_private.profile_photos where school_id=p_school_id and user_id=actor;
 end if;
 return jsonb_build_object('jpeg_base64',canonical);
end $$;
revoke all on function public.schools_my_profile_photo(uuid,text,text) from public,anon,authenticated;
grant execute on function public.schools_my_profile_photo(uuid,text,text) to authenticated;
