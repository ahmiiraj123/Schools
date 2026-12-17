begin;
-- Only explicitly enabled schools may use the broker; no school is enabled here.
create table schools_private.policy_file_school_access(
 school_id uuid primary key references public.schools(id) on delete cascade
);
alter table schools_private.policy_file_school_access enable row level security;
revoke all on schools_private.policy_file_school_access from public,anon,authenticated,service_role;

create function schools_private.policy_file_school_enabled(p_school_id uuid) returns boolean
language sql stable set search_path='' as $$
 select schools_private.policy_files_enabled() and exists(
   select 1 from schools_private.policy_file_school_access s where s.school_id=p_school_id);
$$;
revoke all on function schools_private.policy_file_school_enabled(uuid) from public,anon,authenticated,service_role;

create or replace function schools_private.policy_file_availability(p_school_id uuid) returns boolean
language plpgsql stable security definer set search_path='' as $$
begin
 perform schools_private.require_document_role(p_school_id,false);
 if (select auth.jwt()->>'aal') is distinct from 'aal2' then
   raise exception 'Verified multifactor sign-in required' using errcode='42501';
 end if;
 return schools_private.policy_file_school_enabled(p_school_id);
end;
$$;

create or replace function schools_private.policy_file_access(p_school_id uuid,p_document_id uuid,p_action text)
returns table(object_key text,file_bytes integer,sha256 text)
language plpgsql volatile security definer set search_path='' as $$
begin
 perform schools_private.require_document_role(p_school_id,false);
 if (select auth.jwt()->>'aal') is distinct from 'aal2' then
   raise exception 'Verified multifactor sign-in required' using errcode='42501';
 end if;
 if not schools_private.policy_file_school_enabled(p_school_id) then raise exception 'Policy file transfer is disabled' using errcode='42501'; end if;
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

create or replace function schools_private.policy_file_statuses(p_school_id uuid,p_document_ids uuid[])
returns table(document_id uuid,stored boolean)
language plpgsql stable security definer set search_path='' as $$
begin
 perform schools_private.require_document_role(p_school_id,false);
 if (select auth.jwt()->>'aal') is distinct from 'aal2' then
   raise exception 'Verified multifactor sign-in required' using errcode='42501';
 end if;
 if not schools_private.policy_file_school_enabled(p_school_id) then return; end if;
 if coalesce(cardinality(p_document_ids),0) not between 1 and 50 then
  raise exception 'Select between 1 and 50 document records' using errcode='22023';
 end if;
 return query select d.id,d.policy_file_bytes is not null
 from schools_private.school_documents d
 where d.school_id=p_school_id and d.id=any(p_document_ids)
 and d.state='draft_metadata' and d.extension='pdf'
 and d.kind in ('policy','form','staff_resource','public_notice');
end;
$$;

create or replace function schools_private.finalize_policy_file(p_school_id uuid,p_document_id uuid,p_actor_user_id uuid,p_file_bytes integer,p_sha256 text)
returns void language plpgsql security definer set search_path='' as $$
begin
 if not schools_private.policy_file_school_enabled(p_school_id) then raise exception 'Policy file transfer is disabled' using errcode='42501'; end if;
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
commit;
