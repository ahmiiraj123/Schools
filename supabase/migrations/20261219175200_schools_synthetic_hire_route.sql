begin;
-- The staged Edge route can only prepare an approved hire for a reserved
-- synthetic tenant and address. This does not broaden browser RPC grants.
create function public.schools_reserve_synthetic_recruitment_hire(p_actor_id uuid,p_school_id uuid,p_application_id uuid)
returns jsonb language plpgsql security definer set search_path='' as $$
begin
 perform 1 from public.schools s where s.id=p_school_id and s.status='active'
  and left(s.slug,10)='synthetic-' for update;
 if not found then return jsonb_build_object('code','not_authorized');end if;
 perform 1 from schools_private.recruitment_applications a
 where a.school_id=p_school_id and a.id=p_application_id and a.portal_intake_id is not null
  and a.email~'^[a-z0-9][a-z0-9._+-]{0,60}@example\.invalid$' for update;
 if not found then return jsonb_build_object('code','invalid_request');end if;
 return public.schools_reserve_recruitment_hire(p_actor_id,p_school_id,p_application_id);
end $$;
revoke all on function public.schools_reserve_synthetic_recruitment_hire(uuid,uuid,uuid) from public,anon,authenticated,service_role;
grant execute on function public.schools_reserve_synthetic_recruitment_hire(uuid,uuid,uuid) to service_role;
notify pgrst,'reload schema';
commit;
