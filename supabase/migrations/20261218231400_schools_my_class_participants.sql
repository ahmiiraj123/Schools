begin;

create table if not exists schools_private.class_participant_visibility (
  school_id uuid primary key references public.schools(id) on delete cascade
);
alter table schools_private.class_participant_visibility enable row level security;
revoke all on schools_private.class_participant_visibility from public, anon, authenticated;

-- The requested pilot is confined to Dawn. Other schools remain off.
insert into schools_private.class_participant_visibility (school_id)
select id from public.schools where slug = 'dsc'
on conflict do nothing;

create or replace function schools_private.my_class_participants(
  p_school_id uuid, p_expected_class_id uuid, p_offset integer
) returns jsonb
language plpgsql stable security definer set search_path = ''
as $fn$
declare
  viewer uuid := auth.uid();
  own_class uuid;
  page_offset integer := greatest(0, least(coalesce(p_offset,0),10000));
begin
  if viewer is null or not schools_private.has_role(p_school_id,array['student']::public.school_role[]) then
    raise exception 'Student access required' using errcode = '42501';
  end if;

  select case when count(distinct s.class_id)=1 then min(s.class_id::text)::uuid end
    into own_class from public.school_students s
   where s.school_id=p_school_id and s.user_id=viewer;

  if own_class is null or own_class is distinct from p_expected_class_id then
    raise exception 'Own class required' using errcode = '42501';
  end if;
  if not exists(select 1 from schools_private.class_participant_visibility v where v.school_id=p_school_id) then
    return jsonb_build_object('enabled',false,'names','[]'::jsonb,'has_more',false);
  end if;

  return (
    with page as (
      select s.display_name,s.id
        from public.school_students s
        where s.school_id=p_school_id and s.class_id=own_class
          and nullif(btrim(s.display_name),'') is not null
        order by lower(s.display_name),s.id
        limit 51 offset page_offset
    ), shown as (
      select display_name,id from page order by lower(display_name),id limit 50
    )
    select jsonb_build_object('enabled',true,'names',
      coalesce((select jsonb_agg(display_name order by lower(display_name),id) from shown),'[]'::jsonb),
      'has_more',(select count(*)>50 from page))
  );
end;
$fn$;

create or replace function public.schools_my_class_participants(
  p_school_id uuid, p_expected_class_id uuid, p_offset integer default 0
) returns jsonb
language sql stable security invoker set search_path = ''
as $$ select schools_private.my_class_participants(p_school_id,p_expected_class_id,p_offset) $$;

revoke all on function schools_private.my_class_participants(uuid,uuid,integer) from public, anon, authenticated;
grant execute on function schools_private.my_class_participants(uuid,uuid,integer) to authenticated;
revoke all on function public.schools_my_class_participants(uuid,uuid,integer) from public, anon, authenticated;
grant execute on function public.schools_my_class_participants(uuid,uuid,integer) to authenticated;

commit;
