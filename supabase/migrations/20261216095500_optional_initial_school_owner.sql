-- A platform operator can register a pending school before an owner account is ready.
-- Legacy clients that explicitly select an owner continue to work.
create or replace function schools_private.write_create_school(
  p_name text, p_slug text, p_owner_user_id uuid, p_branch_name text
)
returns uuid
language plpgsql
security definer
set search_path to ''
as $function$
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
