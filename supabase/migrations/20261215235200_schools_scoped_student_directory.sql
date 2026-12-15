create function schools_private.directory_choices(t uuid,purpose text,term text,max_rows integer,page_offset integer)
returns table(id uuid,display_name text) language plpgsql stable security definer set search_path='' as $$
declare roles public.school_role[];
begin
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
end $$;
revoke all on function schools_private.directory_choices(uuid,text,text,integer,integer) from public,anon,authenticated;
grant execute on function schools_private.directory_choices(uuid,text,text,integer,integer) to authenticated;
create function public.schools_directory_choices(p_school_id uuid,p_purpose text,p_search text default null,p_limit integer default 50,p_offset integer default 0)
returns table(id uuid,display_name text) language sql stable security invoker set search_path='' as $$
select * from schools_private.directory_choices(p_school_id,p_purpose,p_search,p_limit,p_offset)
$$;
revoke all on function public.schools_directory_choices(uuid,text,text,integer,integer) from public,anon,authenticated;
grant execute on function public.schools_directory_choices(uuid,text,text,integer,integer) to authenticated;