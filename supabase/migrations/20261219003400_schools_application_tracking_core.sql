begin;
create table schools_private.application_portals (
 id uuid primary key default gen_random_uuid(),
 school_id uuid not null references public.schools(id) on delete cascade,
 kind text not null check(kind in ('admission','job')),
 email text not null check(email=lower(btrim(email)) and length(email) between 3 and 254),
 contact_type text not null check(contact_type in ('self','guardian') and (kind<>'job' or contact_type='self')),
 target_id uuid not null,
 reference text unique check(reference~'^(ADM|JOB)-[A-F0-9]{16}$'),
 source_id uuid,
 stage text,
 verified_at timestamptz,
 submitted_at timestamptz,
 closed_at timestamptz,
 created_at timestamptz not null default statement_timestamp(),
 unique(school_id,kind,source_id),
 check((source_id is null and stage is null and submitted_at is null and reference is null) or
       (source_id is not null and submitted_at is not null and reference is not null and stage is not null))
);
create table schools_private.application_portal_keys (
 digest bytea primary key check(octet_length(digest)=32),
 portal_id uuid not null references schools_private.application_portals(id) on delete cascade,
 purpose text not null check(purpose in ('link','session')),
 expires_at timestamptz not null,
 consumed_at timestamptz
);
create index application_portal_keys_scope on schools_private.application_portal_keys(portal_id,purpose);
create table schools_private.application_mail_limits (
 school_id uuid not null,
 address_digest bytea not null,
 window_start timestamptz not null,
 sent_count integer not null check(sent_count>=1),
 primary key(school_id,address_digest,window_start)
);
alter table schools_private.application_portals enable row level security;
alter table schools_private.application_portal_keys enable row level security;
alter table schools_private.application_mail_limits enable row level security;
revoke all on schools_private.application_portals,schools_private.application_portal_keys,schools_private.application_mail_limits from public,anon,authenticated,service_role;

create function schools_private.portal_new_key(p_portal uuid,p_purpose text,p_ttl interval)
returns text language plpgsql security definer set search_path='' as $$
declare v_token text:=encode(extensions.gen_random_bytes(32),'hex');
begin
 insert into schools_private.application_portal_keys(digest,portal_id,purpose,expires_at)
 values(extensions.digest(v_token,'sha256'),p_portal,p_purpose,statement_timestamp()+p_ttl);
 return v_token;
end;
$$;
revoke all on function schools_private.portal_new_key(uuid,text,interval) from public,anon,authenticated,service_role;

create function public.schools_portal_request_link(p_school_id uuid,p_kind text,p_email text,p_reference text default null,p_contact_type text default null,p_target uuid default null)
returns jsonb language plpgsql security definer set search_path='' as $$
declare v_email text:=lower(btrim(p_email)); v_portal uuid; v_count integer;
begin
 if p_kind is null or p_kind not in ('admission','job') or v_email is null or length(v_email)>254 or
    v_email !~ '^[^[:space:]@]+@[^[:space:]@]+$' or
    not exists(select 1 from public.schools s where s.id=p_school_id and s.status='active') then return null;end if;
 insert into schools_private.application_mail_limits as l(school_id,address_digest,window_start,sent_count)
 values(p_school_id,extensions.digest(v_email,'sha256'),date_trunc('hour',statement_timestamp()),1)
 on conflict(school_id,address_digest,window_start) do update set sent_count=least(l.sent_count+1,6)
 returning sent_count into v_count;
 if v_count>5 then return null;end if;
 if p_reference is null then
  if p_target is null or p_contact_type is null or p_contact_type not in ('self','guardian') or
   (p_kind='job' and p_contact_type<>'self') then return null;end if;
  perform pg_advisory_xact_lock(hashtextextended(p_school_id::text||':'||p_kind||':'||v_email,0));
  select p.id into v_portal from schools_private.application_portals p where p.school_id=p_school_id and p.kind=p_kind
   and p.email=v_email and p.target_id=p_target and p.contact_type=p_contact_type and p.closed_at is null
   and p.reference is null and p.created_at>statement_timestamp()-interval '7 days'
   order by p.created_at desc limit 1;
  if v_portal is null then
   insert into schools_private.application_portals(school_id,kind,email,contact_type,target_id)
   values(p_school_id,p_kind,v_email,p_contact_type,p_target) returning id into v_portal;
  end if;
 else
  if p_reference!~'^(ADM|JOB)-[A-F0-9]{16}$' then return null;end if;
  select p.id into v_portal from schools_private.application_portals p where p.school_id=p_school_id
   and p.kind=p_kind and p.email=v_email and p.reference=p_reference and p.closed_at is null;
 end if;
 if v_portal is null then return null;end if;
 return jsonb_build_object('token',schools_private.portal_new_key(v_portal,'link',interval '20 minutes'));
end;
$$;
revoke all on function public.schools_portal_request_link(uuid,text,text,text,text,uuid) from public,anon,authenticated,service_role;
grant execute on function public.schools_portal_request_link(uuid,text,text,text,text,uuid) to service_role;

create function public.schools_portal_exchange(p_school_id uuid,p_token text)
returns text language plpgsql security definer set search_path='' as $$
declare v_portal uuid;
begin
 if p_token is null or length(p_token)<>64 or p_token!~'^[a-f0-9]{64}$' then return null;end if;
 update schools_private.application_portal_keys k set consumed_at=statement_timestamp()
 where k.digest=extensions.digest(p_token,'sha256') and k.purpose='link' and k.consumed_at is null and k.expires_at>statement_timestamp()
 and exists(select 1 from schools_private.application_portals p where p.id=k.portal_id and p.school_id=p_school_id and p.closed_at is null)
 returning k.portal_id into v_portal;
 if v_portal is null then return null;end if;
 update schools_private.application_portals p set verified_at=coalesce(p.verified_at,statement_timestamp())
 where p.id=v_portal and p.closed_at is null;
 if not found then return null;end if;
 return schools_private.portal_new_key(v_portal,'session',interval '2 hours');
end;
$$;
revoke all on function public.schools_portal_exchange(uuid,text) from public,anon,authenticated,service_role;
grant execute on function public.schools_portal_exchange(uuid,text) to service_role;

create function public.schools_portal_session_context(p_session text,p_kind text,p_school_id uuid)
returns jsonb language sql stable security definer set search_path='' as $$
 select jsonb_build_object('email',p.email,'intake_id',p.id,'application_number',p.reference,
  'contact_type',p.contact_type,'target_id',p.target_id,'kind',p.kind,'stage',p.stage)
 from schools_private.application_portals p join schools_private.application_portal_keys k on k.portal_id=p.id
 where length(p_session)=64 and p_session~'^[a-f0-9]{64}$' and k.digest=extensions.digest(p_session,'sha256')
 and k.purpose='session' and k.consumed_at is null and k.expires_at>statement_timestamp() and p.school_id=p_school_id
 and (p_kind is null or p.kind=p_kind) and p.verified_at is not null and p.closed_at is null
 and (p.reference is not null or p.created_at>statement_timestamp()-interval '7 days')
$$;
revoke all on function public.schools_portal_session_context(text,text,uuid) from public,anon,authenticated,service_role;
grant execute on function public.schools_portal_session_context(text,text,uuid) to service_role;

-- The Edge coordinator may invoke this only after an authorized domain finalizer succeeds.
-- Application mail is queued by the coordinator, not a publicly callable operation.
create function public.schools_portal_finalize(p_school_id uuid,p_kind text,p_session text,p_source_id uuid)
returns jsonb language plpgsql security definer set search_path='' as $$
declare v_context jsonb; v_row schools_private.application_portals%rowtype; v_number text;
begin
 if p_kind is null or p_source_id is null then return null;end if;
 v_context:=public.schools_portal_session_context(p_session,p_kind,p_school_id);
 if v_context is null then return null;end if;
 select p.* into v_row from schools_private.application_portals p where p.id=(v_context->>'intake_id')::uuid and p.closed_at is null for update;
 if not found or (v_row.source_id is not null and v_row.source_id<>p_source_id) then return null;end if;
 if v_row.reference is not null then return jsonb_build_object('applicationNumber',v_row.reference,'stage',v_row.stage,'alreadySubmitted',true);end if;
 v_number:=case when v_row.kind='job' then 'JOB-' else 'ADM-' end||upper(encode(extensions.gen_random_bytes(8),'hex'));
 update schools_private.application_portals p set reference=v_number,source_id=p_source_id,submitted_at=statement_timestamp(),
  stage=case when v_row.kind='job' then 'received' else 'submitted' end where p.id=v_row.id returning p.* into v_row;
 return jsonb_build_object('applicationNumber',v_number,'stage',v_row.stage,'token',schools_private.portal_new_key(v_row.id,'link',interval '20 minutes'));
end;
$$;
revoke all on function public.schools_portal_finalize(uuid,text,text,uuid) from public,anon,authenticated,service_role;
grant execute on function public.schools_portal_finalize(uuid,text,text,uuid) to service_role;

-- Called from the approved domain transition rather than from the applicant interface.
create function schools_private.portal_sync_stage(p_school_id uuid,p_kind text,p_source_id uuid,p_stage text)
returns void language sql security definer set search_path='' as $$
 update schools_private.application_portals p set stage=p_stage,
  closed_at=case when p_stage in ('enrolled','hired') then statement_timestamp() else p.closed_at end
 where p.school_id=p_school_id and p.kind=p_kind and p.source_id=p_source_id and p.closed_at is null
 and (p_kind='admission' and p_stage in ('submitted','interview','accepted','declined','enrolled')
  or p_kind='job' and p_stage in ('received','reviewing','interview','closed','declined','hired'))
$$;
revoke all on function schools_private.portal_sync_stage(uuid,text,uuid,text) from public,anon,authenticated,service_role;
commit;
