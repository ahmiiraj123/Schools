begin;
create table schools_private.policy_file_switch(singleton boolean primary key default true check(singleton), enabled boolean not null default false,
 changed_by uuid, changed_at timestamptz);
alter table schools_private.policy_file_switch enable row level security;
revoke all on schools_private.policy_file_switch from public,anon,authenticated;
insert into schools_private.policy_file_switch(singleton) values(true);
alter table schools_private.school_documents
 add column policy_file_bytes integer check(policy_file_bytes between 8 and 5242880),
 add column policy_file_sha256 text check(policy_file_sha256 ~ '^[0-9a-f]{64}$'),
 add column policy_file_uploaded_at timestamptz,
 add constraint schools_document_policy_file_complete check(num_nonnulls(policy_file_bytes,policy_file_sha256,policy_file_uploaded_at) in (0,3));

create function schools_private.policy_bucket_config_ok() returns boolean language sql stable set search_path='' as $$
 select exists(select 1 from storage.buckets b where b.id='schools-private-documents' and b.public is false
  and b.file_size_limit between 8 and 5242880 and b.allowed_mime_types=array['application/pdf']::text[]);
$$;
create function schools_private.policy_files_enabled() returns boolean language sql stable set search_path='' as $$
 select coalesce((select s.enabled from schools_private.policy_file_switch s where s.singleton),false)
   and schools_private.policy_bucket_config_ok();
$$;
create function schools_private.set_policy_file_feature(p_enabled boolean) returns void
language plpgsql security definer set search_path='' as $$
begin
 if not schools_private.operator() or p_enabled is null then raise exception 'Platform authorization required' using errcode='42501'; end if;
 if p_enabled and not schools_private.policy_bucket_config_ok() then raise exception 'Private PDF-only 5 MiB bucket is required'; end if;
 update schools_private.policy_file_switch set enabled=p_enabled,changed_by=auth.uid(),changed_at=now() where singleton and enabled is distinct from p_enabled;
 if not found then raise exception 'Policy file feature unchanged'; end if;
end;
$$;
create function schools_private.policy_file_availability(p_school_id uuid) returns boolean
language plpgsql stable security definer set search_path='' as $$
begin
 perform schools_private.require_document_role(p_school_id,false);
 return schools_private.policy_files_enabled();
end;
$$;
create function schools_private.policy_file_access(p_school_id uuid,p_document_id uuid,p_action text)
returns table(object_key text,file_bytes integer,sha256 text)
language plpgsql volatile security definer set search_path='' as $$
begin
 perform schools_private.require_document_role(p_school_id,false);
 if not schools_private.policy_files_enabled() then raise exception 'Policy file transfer is disabled' using errcode='42501'; end if;
 if p_action is null or p_action not in ('upload','download') then raise exception 'Invalid file action'; end if;
 return query select d.school_id::text||'/'||d.id::text||'.pdf',d.policy_file_bytes,d.policy_file_sha256
 from schools_private.school_documents d
 where d.school_id=p_school_id and d.id=p_document_id and d.state='draft_metadata' and d.extension='pdf'
 and d.kind in ('policy','form','staff_resource','public_notice')
 and ((p_action='upload' and d.policy_file_bytes is null) or (p_action='download' and d.policy_file_bytes is not null));
 if not found then raise exception 'Policy file not available'; end if;
 if p_action='download' then perform schools_private.log_write(p_school_id,'document.policy_file.download_requested',p_document_id); end if;
end;
$$;
revoke all on function schools_private.policy_bucket_config_ok(),schools_private.policy_files_enabled() from public,anon,authenticated;
create function public.schools_set_policy_file_feature(p_enabled boolean) returns void language sql security invoker set search_path='' as $$
 select schools_private.set_policy_file_feature(p_enabled);
$$;
create function public.schools_policy_file_availability(p_school_id uuid) returns boolean language sql stable security invoker set search_path='' as $$
 select schools_private.policy_file_availability(p_school_id);
$$;
create function public.schools_policy_file_access(p_school_id uuid,p_document_id uuid,p_action text)
returns table(object_key text,file_bytes integer,sha256 text)
language sql volatile security invoker set search_path='' as $$
 select * from schools_private.policy_file_access(p_school_id,p_document_id,p_action);
$$;
revoke all on function schools_private.set_policy_file_feature(boolean),schools_private.policy_file_availability(uuid),
 schools_private.policy_file_access(uuid,uuid,text),public.schools_set_policy_file_feature(boolean),
 public.schools_policy_file_availability(uuid),public.schools_policy_file_access(uuid,uuid,text) from public,anon,authenticated;
grant execute on function schools_private.set_policy_file_feature(boolean),schools_private.policy_file_availability(uuid),
 schools_private.policy_file_access(uuid,uuid,text),public.schools_set_policy_file_feature(boolean),
 public.schools_policy_file_availability(uuid),public.schools_policy_file_access(uuid,uuid,text) to authenticated;

create function schools_private.finalize_policy_file(p_school_id uuid,p_document_id uuid,p_actor_user_id uuid,p_file_bytes integer,p_sha256 text)
returns void language plpgsql security definer set search_path='' as $$
begin
 if not schools_private.policy_files_enabled() then raise exception 'Policy file transfer is disabled' using errcode='42501'; end if;
 if not exists(select 1 from public.school_memberships m join public.schools s on s.id=m.school_id where m.school_id=p_school_id
  and m.user_id=p_actor_user_id and m.active and m.role in ('owner','administrator') and s.status='active') then
  raise exception 'Actor authorization required' using errcode='42501'; end if;
 if not exists(select 1 from storage.objects o where o.bucket_id='schools-private-documents'
  and o.name=p_school_id::text||'/'||p_document_id::text||'.pdf'
  and o.metadata->>'mimetype'='application/pdf' and o.metadata->>'size'=p_file_bytes::text) then
  raise exception 'Policy file object missing or does not match'; end if;
 update schools_private.school_documents set policy_file_bytes=p_file_bytes,policy_file_sha256=p_sha256,policy_file_uploaded_at=now()
 where school_id=p_school_id and id=p_document_id and state='draft_metadata' and extension='pdf'
 and kind in ('policy','form','staff_resource','public_notice') and policy_file_bytes is null;
 if not found then raise exception 'Policy file metadata missing, archived or already linked'; end if;
 insert into schools_private.audit_log(school_id,actor_id,action,target_id)
 values(p_school_id,p_actor_user_id,'document.policy_file.uploaded',p_document_id);
end;
$$;
grant usage on schema schools_private to service_role;
create function public.schools_finalize_policy_file(p_school_id uuid,p_document_id uuid,p_actor_user_id uuid,p_file_bytes integer,p_sha256 text)
returns void language sql security invoker set search_path='' as $$
 select schools_private.finalize_policy_file(p_school_id,p_document_id,p_actor_user_id,p_file_bytes,p_sha256);
$$;
revoke all on function schools_private.finalize_policy_file(uuid,uuid,uuid,integer,text),public.schools_finalize_policy_file(uuid,uuid,uuid,integer,text)
 from public,anon,authenticated;
grant execute on function schools_private.finalize_policy_file(uuid,uuid,uuid,integer,text),public.schools_finalize_policy_file(uuid,uuid,uuid,integer,text)
 to service_role;
commit;
