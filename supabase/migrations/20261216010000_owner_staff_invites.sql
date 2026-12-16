begin;
create table schools_private.staff_invites (
 id uuid primary key default gen_random_uuid(),
 school_id uuid not null references public.schools(id),
 invited_by uuid not null,
 email_normalized text,
 role public.school_role not null check (role not in ('owner','parent','student')),
 token_hash bytea not null unique,
 created_at timestamptz not null default now(),
 expires_at timestamptz not null,
 accepted_at timestamptz,
 revoked_at timestamptz,
 check (expires_at>created_at and not (accepted_at is not null and revoked_at is not null))
);
create index school_staff_invites_timeline on schools_private.staff_invites(school_id,created_at desc,id);
alter table schools_private.staff_invites enable row level security;
revoke all on schools_private.staff_invites from public,anon,authenticated,service_role;

create function schools_private.staff_invite_role(p_role public.school_role)
returns boolean language sql immutable set search_path='' as $f$
 select p_role in ('principal','vice_principal','administrator','receptionist','accountant',
 'hr_manager','teacher','librarian','transport_manager','driver','exam_officer','support_staff','nurse');
$f$;
revoke all on function schools_private.staff_invite_role(public.school_role) from public,anon,authenticated,service_role;

create function schools_private.require_staff_inviter(p_school_id uuid)
returns void language plpgsql security definer set search_path='' as $f$
begin
 if (select auth.jwt()->>'aal') is distinct from 'aal2'
    or not coalesce(schools_private.has_role(p_school_id,array['owner']::public.school_role[]),false) then
  raise exception 'School owner verification required' using errcode='42501';
 end if;
end
$f$;
revoke all on function schools_private.require_staff_inviter(uuid) from public,anon,authenticated,service_role;

-- Server-side preparation only. This function does not contact Auth or send email.
create function schools_private.prepare_staff_invite(p_actor uuid,p_school_id uuid,p_email text,p_role public.school_role)
returns jsonb language plpgsql security definer set search_path='' as $f$
declare v_email text:=lower(btrim(p_email)); v_token text; v_id uuid;
 v_now timestamptz:=now(); v_expiry timestamptz:=v_now+interval '24 hours';
begin
 if p_actor is null then raise exception 'School owner verification required' using errcode='42501'; end if;
 if v_email is null or char_length(v_email)>254 or v_email!~'^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$'
  or v_email~'[[:cntrl:]]' or not coalesce(schools_private.staff_invite_role(p_role),false) then
  raise exception 'Enter a staff role and a valid email' using errcode='22023';
 end if;
 perform 1 from public.schools s where s.id=p_school_id and s.status='active' for update;
 if not found then raise exception 'School owner verification required' using errcode='42501'; end if;
 perform 1 from public.school_memberships m where m.school_id=p_school_id and m.user_id=p_actor
  and m.role='owner' and m.active for share;
 if not found then raise exception 'School owner verification required' using errcode='42501'; end if;

 if (select count(*) from schools_private.staff_invites i
    where i.school_id=p_school_id and i.created_at>v_now-interval '1 hour')>=20 then
  raise exception 'Too many invitations. Try again later.' using errcode='54000';
 end if;
 update schools_private.staff_invites i set email_normalized=null
 where i.school_id=p_school_id and i.expires_at<=v_now and i.email_normalized is not null;
 if exists(select 1 from schools_private.staff_invites i
  where i.school_id=p_school_id and i.email_normalized=v_email
    and i.revoked_at is null and i.accepted_at is null and i.expires_at>v_now) then
  raise exception 'A pending invitation already exists for this address in this school' using errcode='22023';
 end if;
 v_token:=encode(extensions.gen_random_bytes(32),'hex');
 insert into schools_private.staff_invites(school_id,invited_by,email_normalized,role,token_hash,expires_at)
 values(p_school_id,p_actor,v_email,p_role,extensions.digest(v_token,'sha256'),v_expiry) returning id into v_id;
 insert into schools_private.audit_log(school_id,actor_id,action,target_id)
 values(p_school_id,p_actor,'staff_invite.prepared',v_id);
 return jsonb_build_object('invite_id',v_id,'expires_at',v_expiry,'token',v_token);
end
$f$;

create function schools_private.revoke_staff_invite(p_school_id uuid,p_invite_id uuid)
returns boolean language plpgsql security definer set search_path='' as $f$
begin
 perform schools_private.require_staff_inviter(p_school_id);
 update schools_private.staff_invites i set revoked_at=now(),email_normalized=null
  where i.school_id=p_school_id and i.id=p_invite_id and i.accepted_at is null and i.revoked_at is null;
 if not found then return false; end if;
 perform schools_private.log_write(p_school_id,'staff_invite.revoked',p_invite_id);
 return true;
end
$f$;

create function schools_private.list_staff_invites(p_school_id uuid,p_limit integer,p_offset integer)
returns table(invite_id uuid,role public.school_role,status text,created_at timestamptz,expires_at timestamptz)
language plpgsql stable security definer set search_path='' as $f$
begin
 perform schools_private.require_staff_inviter(p_school_id);
 return query select i.id,i.role,case when i.accepted_at is not null then 'accepted'
  when i.revoked_at is not null then 'revoked' when i.expires_at<=now() then 'expired' else 'pending' end,
  i.created_at,i.expires_at
 from schools_private.staff_invites i where i.school_id=p_school_id
 order by i.created_at desc,i.id limit least(50,greatest(1,coalesce(p_limit,25)))
 offset least(10000,greatest(0,coalesce(p_offset,0)));
end
$f$;

create function schools_private.accept_staff_invite(p_token text)
returns jsonb language plpgsql security definer set search_path='' as $f$
declare v_uid uuid:=auth.uid(); v_email text; v_invite schools_private.staff_invites;
 v_school_id uuid; v_active boolean; v_now timestamptz:=now();
begin
 if v_uid is null or p_token is null or p_token!~'^[0-9a-f]{64}$' then
   raise exception 'Invitation unavailable' using errcode='42501';
 end if;
 select lower(btrim(u.email)) into v_email from auth.users u
 where u.id=v_uid and u.email_confirmed_at is not null for share;
 if not found or v_email is null then raise exception 'Invitation unavailable' using errcode='42501'; end if;

 select i.school_id into v_school_id from schools_private.staff_invites i
 where i.token_hash=extensions.digest(p_token,'sha256');
 perform 1 from public.schools s where s.id=v_school_id and s.status='active' for share;
 if not found then raise exception 'Invitation unavailable' using errcode='42501'; end if;
 select i.* into v_invite from schools_private.staff_invites i
 where i.token_hash=extensions.digest(p_token,'sha256') and i.school_id=v_school_id for update;
 if not found or v_invite.accepted_at is not null or v_invite.revoked_at is not null
  or v_invite.expires_at<=v_now or v_invite.email_normalized is distinct from v_email
  or not coalesce(schools_private.staff_invite_role(v_invite.role),false) then
  raise exception 'Invitation unavailable' using errcode='42501';
 end if;

 perform 1 from public.school_memberships m where m.school_id=v_invite.school_id
  and m.user_id=v_invite.invited_by and m.role='owner' and m.active for share;
 if not found then raise exception 'Invitation unavailable' using errcode='42501'; end if;
 insert into public.school_memberships(school_id,user_id,role,active)
  values(v_invite.school_id,v_uid,v_invite.role,true) on conflict(school_id,user_id,role) do nothing;
 if not found then
   select m.active into v_active from public.school_memberships m
   where m.school_id=v_invite.school_id and m.user_id=v_uid and m.role=v_invite.role for share;
   if not coalesce(v_active,false) then raise exception 'Invitation unavailable' using errcode='42501'; end if;
 end if;
 update schools_private.staff_invites i set accepted_at=v_now,email_normalized=null where i.id=v_invite.id;
 perform schools_private.log_write(v_invite.school_id,'staff_invite.accepted',v_invite.id);
 return jsonb_build_object('school_id',v_invite.school_id,'role',v_invite.role,'accepted_at',v_now);
end
$f$;

create function schools_private.assert_staff_inviter(p_school_id uuid)
returns uuid language plpgsql stable security definer set search_path='' as $f$
begin
 perform schools_private.require_staff_inviter(p_school_id);
 return auth.uid();
end
$f$;
create function public.schools_assert_staff_inviter(p_school_id uuid)
returns uuid language sql stable security invoker set search_path='' as $f$
select schools_private.assert_staff_inviter(p_school_id);
$f$;
create function public.schools_prepare_staff_invite(p_actor uuid,p_school_id uuid,p_email text,p_role public.school_role)
returns jsonb language sql security invoker set search_path='' as $f$
select schools_private.prepare_staff_invite(p_actor,p_school_id,p_email,p_role);
$f$;
create function public.schools_revoke_staff_invite(p_school_id uuid,p_invite_id uuid)
returns boolean language sql security invoker set search_path='' as $f$
select schools_private.revoke_staff_invite(p_school_id,p_invite_id);
$f$;
create function public.schools_list_staff_invites(p_school_id uuid,p_limit integer default 25,p_offset integer default 0)
returns table(invite_id uuid,role public.school_role,status text,created_at timestamptz,expires_at timestamptz)
language sql stable security invoker set search_path='' as $f$
select * from schools_private.list_staff_invites(p_school_id,p_limit,p_offset);
$f$;
create function public.schools_accept_staff_invite(p_token text)
returns jsonb language sql security invoker set search_path='' as $f$
select schools_private.accept_staff_invite(p_token);
$f$;

revoke all on function schools_private.assert_staff_inviter(uuid),
 schools_private.revoke_staff_invite(uuid,uuid),schools_private.list_staff_invites(uuid,integer,integer),
 schools_private.accept_staff_invite(text),public.schools_assert_staff_inviter(uuid),
 public.schools_revoke_staff_invite(uuid,uuid),public.schools_list_staff_invites(uuid,integer,integer),
 public.schools_accept_staff_invite(text) from public,anon,authenticated,service_role;
grant execute on function schools_private.assert_staff_inviter(uuid),
 schools_private.revoke_staff_invite(uuid,uuid),schools_private.list_staff_invites(uuid,integer,integer),
 schools_private.accept_staff_invite(text),public.schools_assert_staff_inviter(uuid),
 public.schools_revoke_staff_invite(uuid,uuid),public.schools_list_staff_invites(uuid,integer,integer),
 public.schools_accept_staff_invite(text) to authenticated;
revoke all on function schools_private.prepare_staff_invite(uuid,uuid,text,public.school_role),
 public.schools_prepare_staff_invite(uuid,uuid,text,public.school_role) from public,anon,authenticated,service_role;
grant execute on function schools_private.prepare_staff_invite(uuid,uuid,text,public.school_role),
 public.schools_prepare_staff_invite(uuid,uuid,text,public.school_role) to service_role;
commit;
