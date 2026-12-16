create function schools_private.platform_school_picker(p_query text,p_limit integer,p_offset integer)
returns table(id uuid,name text,slug text,status text)
language plpgsql stable security definer set search_path='' as $$
declare v_query text:=lower(btrim(coalesce(p_query,'')));
begin
 if not schools_private.operator() then raise exception 'Platform authorization required' using errcode='42501'; end if;
 if char_length(v_query)>120 or coalesce(p_limit,0) not between 1 and 50 or coalesce(p_offset,-1) not between 0 and 1000000 then
  raise exception 'Invalid school search or page' using errcode='22023';
 end if;
 return query select s.id,s.name,s.slug,s.status from public.schools s
  where v_query='' or strpos(lower(s.name),v_query)>0 or strpos(lower(s.slug),v_query)>0
  order by lower(s.name),s.id limit p_limit offset p_offset;
end $$;
create function public.schools_platform_school_picker(p_query text default '',p_limit integer default 25,p_offset integer default 0)
returns table(id uuid,name text,slug text,status text)
language sql stable security invoker set search_path='' as $$
 select * from schools_private.platform_school_picker(p_query,p_limit,p_offset)
$$;
revoke all on function schools_private.platform_school_picker(text,integer,integer),public.schools_platform_school_picker(text,integer,integer) from public,anon,authenticated;
grant execute on function schools_private.platform_school_picker(text,integer,integer),public.schools_platform_school_picker(text,integer,integer) to authenticated;

