begin;
create table schools_private.first_owner_invites(
 request_id uuid primary key default gen_random_uuid(),
 school_id uuid not null unique references public.schools(id),
 email text not null unique,
 actor_id uuid not null,
 status text not null default 'submitting' check(status in ('submitting','invite_requested','needs_review')),
 auth_user_id uuid,
 created_at timestamptz not null default now(),
 updated_at timestamptz not null default now(),
 check((status='invite_requested')=(auth_user_id is not null)));
alter table schools_private.first_owner_invites enable row level security;
revoke all on schools_private.first_owner_invites from public,anon,authenticated,service_role;

create function schools_private.first_owner_invite_actor()
returns uuid language plpgsql stable security definer set search_path='' as $$
begin
 if not schools_private.operator() then raise exception 'Platform MFA required' using errcode='42501'; end if;
 return auth.uid();
end; $$;

create function schools_private.first_owner_invite_reserve(p_school_id uuid,p_email text,p_actor_id uuid)
returns jsonb language plpgsql security definer set search_path='' as $$
declare
 normalized text:=lower(btrim(p_email)); school_status text;
 prior schools_private.first_owner_invites%rowtype; request uuid;
begin
 if not exists(select 1 from schools_private.platform_operators p where p.user_id=p_actor_id) then
  return jsonb_build_object('code','not_authorized');
 end if;
 if normalized is null or length(normalized)>254 or normalized !~ '^[^[:space:]@]+@[^[:space:]@]+[.][^[:space:]@]+$' then
  return jsonb_build_object('code','invalid_request');
 end if;
 select s.status into school_status from public.schools s where s.id=p_school_id for update;
 if school_status is null then return jsonb_build_object('code','invalid_request'); end if;
 if school_status='suspended' then return jsonb_build_object('code','not_authorized'); end if;
 perform pg_advisory_xact_lock(hashtextextended('schools-first-owner-email:'||normalized,0));
 perform pg_advisory_xact_lock(hashtextextended('schools-first-owner-actor:'||p_actor_id::text,0));
 select * into prior from schools_private.first_owner_invites r where r.school_id=p_school_id;
 if found and prior.status='invite_requested' and prior.email=normalized
    and exists(select 1 from public.school_memberships m where m.school_id=p_school_id and m.role='owner' and m.active and m.user_id=prior.auth_user_id) then
  return jsonb_build_object('code','invite_requested');
 end if;
 if exists(select 1 from public.school_memberships m where m.school_id=p_school_id and m.role='owner' and m.active) then
  return jsonb_build_object('code','owner_already_assigned');
 end if;
 if prior.request_id is not null then
  return jsonb_build_object('code',case when prior.status='submitting' and prior.created_at>now()-interval '5 minutes'
   then 'invite_in_progress' else 'invite_needs_review' end);
 end if;
 if exists(select 1 from schools_private.first_owner_invites r where r.email=normalized) or
    exists(select 1 from auth.users a where lower(a.email)=normalized) then
  return jsonb_build_object('code','existing_account');
 end if;
 if (select count(*) from schools_private.first_owner_invites r where r.actor_id=p_actor_id and r.created_at>now()-interval '1 hour')>=10 then
  return jsonb_build_object('code','temporarily_unavailable');
 end if;
 insert into schools_private.first_owner_invites(school_id,email,actor_id)
 values(p_school_id,normalized,p_actor_id) returning request_id into request;
 insert into schools_private.audit_log(school_id,actor_id,action,target_id)
 values(p_school_id,p_actor_id,'platform.owner.invite_reserved',p_school_id);
 return jsonb_build_object('code','reserved','request_id',request);
end; $$;

create function schools_private.first_owner_invite_finish(p_request_id uuid,p_school_id uuid,p_auth_user_id uuid)
returns jsonb language plpgsql security definer set search_path='' as $$
declare school_status text; req schools_private.first_owner_invites%rowtype;
begin
 select s.status into school_status from public.schools s where s.id=p_school_id for update;
 if not found then return jsonb_build_object('code','invite_needs_review'); end if;
 select * into req from schools_private.first_owner_invites r
 where r.school_id=p_school_id and r.request_id=p_request_id for update;
 if not found then return jsonb_build_object('code','invite_needs_review'); end if;
 if req.status='invite_requested' then
  return jsonb_build_object('code',case when req.auth_user_id=p_auth_user_id then 'invite_requested' else 'invite_needs_review' end);
 end if;
 if req.status='needs_review' then return jsonb_build_object('code','invite_needs_review'); end if;
 if p_auth_user_id is null or school_status='suspended'
  or not exists(select 1 from schools_private.platform_operators p where p.user_id=req.actor_id)
  or exists(select 1 from public.school_memberships m where m.school_id=p_school_id and m.role='owner' and m.active)
  or exists(select 1 from public.school_memberships m where m.user_id=p_auth_user_id)
  or not exists(select 1 from auth.users a where a.id=p_auth_user_id and lower(a.email)=req.email
    and a.deleted_at is null and a.banned_until is null and a.invited_at >= req.created_at
    and a.created_at >= req.created_at and a.raw_user_meta_data->>'schools_first_owner_nonce'=req.request_id::text for share) then
  update schools_private.first_owner_invites set status='needs_review',updated_at=now() where request_id=req.request_id;
  insert into schools_private.audit_log(school_id,actor_id,action,target_id)
  values(p_school_id,req.actor_id,'platform.owner.invite_needs_review',p_school_id);
  return jsonb_build_object('code','invite_needs_review');
 end if;
 insert into public.school_memberships(school_id,user_id,role,active) values(p_school_id,p_auth_user_id,'owner',true);
 update schools_private.first_owner_invites set status='invite_requested',auth_user_id=p_auth_user_id,updated_at=now()
 where request_id=req.request_id;
 insert into schools_private.audit_log(school_id,actor_id,action,target_id)
 values(p_school_id,req.actor_id,'platform.owner.invite_requested',p_auth_user_id);
 return jsonb_build_object('code','invite_requested');
end; $$;
create function public.schools_first_owner_invite_actor()
returns uuid language sql stable security invoker set search_path='' as $$
 select schools_private.first_owner_invite_actor();
$$;
create function public.schools_first_owner_invite_reserve(p_school_id uuid,p_email text,p_actor_id uuid)
returns jsonb language sql security invoker set search_path='' as $$
 select schools_private.first_owner_invite_reserve(p_school_id,p_email,p_actor_id);
$$;
create function public.schools_first_owner_invite_finish(p_request_id uuid,p_school_id uuid,p_auth_user_id uuid)
returns jsonb language sql security invoker set search_path='' as $$
 select schools_private.first_owner_invite_finish(p_request_id,p_school_id,p_auth_user_id);
$$;
revoke all on function schools_private.first_owner_invite_actor(),public.schools_first_owner_invite_actor()
 from public,anon,authenticated,service_role;
grant execute on function schools_private.first_owner_invite_actor(),public.schools_first_owner_invite_actor() to authenticated;
revoke all on function schools_private.first_owner_invite_reserve(uuid,text,uuid),schools_private.first_owner_invite_finish(uuid,uuid,uuid),
 public.schools_first_owner_invite_reserve(uuid,text,uuid),public.schools_first_owner_invite_finish(uuid,uuid,uuid)
 from public,anon,authenticated,service_role;
grant usage on schema schools_private to service_role;
grant execute on function schools_private.first_owner_invite_reserve(uuid,text,uuid),schools_private.first_owner_invite_finish(uuid,uuid,uuid),
 public.schools_first_owner_invite_reserve(uuid,text,uuid),public.schools_first_owner_invite_finish(uuid,uuid,uuid) to service_role;
commit;
