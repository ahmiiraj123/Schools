begin;
create table schools_private.school_documents(
 school_id uuid not null references public.schools(id), id uuid not null default gen_random_uuid(), title text not null,
 kind text not null check(kind in ('policy','form','staff_resource','public_notice','other')),
 extension text not null check(extension in ('pdf','docx','xlsx','txt','png','jpg','jpeg')),
 state text not null default 'draft_metadata' check(state in ('draft_metadata','archived')),
 created_at timestamptz not null default now(), created_by uuid not null,
 archived_at timestamptz, archived_by uuid,
 primary key(school_id,id),
 constraint school_document_title check(length(title) between 1 and 150 and title !~ '[[:cntrl:]]'),
 constraint school_document_archive_status check(
 (state='draft_metadata' and archived_at is null and archived_by is null)
 or (state='archived' and archived_at is not null and archived_by is not null)));
alter table schools_private.school_documents enable row level security;
revoke all on schools_private.school_documents from public,anon,authenticated;
create index school_document_order on schools_private.school_documents(school_id,created_at desc,id);
create index school_membership_audit_order on schools_private.audit_log(school_id,occurred_at desc,id desc)
where action like 'membership.%';

create function schools_private.require_document_role(p_school_id uuid,p_owner_only boolean)
returns void language plpgsql set search_path='' as $$
begin
 if not schools_private.has_role(p_school_id,case when p_owner_only then array['owner']::public.school_role[] else array['owner','administrator']::public.school_role[] end)
 then raise exception 'School document authorization required' using errcode='42501'; end if;
end;
$$;
revoke all on function schools_private.require_document_role(uuid,boolean) from public,anon,authenticated;

-- Mere reservation of a bucket identifier, not a bucket or an upload endpoint.
-- Defense in depth against any future overly permissive Storage client policy.
create policy schools_documents_deny_direct_client on storage.objects
as restrictive for all to anon,authenticated
using (bucket_id <> 'schools-private-documents')
with check (bucket_id <> 'schools-private-documents');


create function schools_private.register_document(p_school_id uuid,p_title text,p_kind text,p_extension text) returns uuid
language plpgsql volatile security definer set search_path='' as $$
declare v_id uuid; begin
 perform schools_private.require_document_role(p_school_id,false);
 perform 1 from public.schools as s where s.id=p_school_id for update;
 insert into schools_private.school_documents(school_id,title,kind,extension,created_by) values(p_school_id,trim(p_title),p_kind,lower(trim(p_extension)),auth.uid()) returning id into v_id;
 perform schools_private.log_write(p_school_id,'document.metadata.register',v_id); return v_id;
end;
$$;
create function public.schools_register_document(p_school_id uuid,p_title text,p_kind text,p_extension text) returns uuid
language sql volatile security invoker set search_path='' as $$
 select schools_private.register_document(p_school_id,p_title,p_kind,p_extension);
$$;
revoke all on function schools_private.register_document(uuid,text,text,text),public.schools_register_document(uuid,text,text,text) from public,anon,authenticated;
grant execute on function schools_private.register_document(uuid,text,text,text),public.schools_register_document(uuid,text,text,text) to authenticated;

create function schools_private.archive_document(p_school_id uuid,p_document_id uuid) returns void
language plpgsql volatile security definer set search_path='' as $$
begin
 perform schools_private.require_document_role(p_school_id,false);
 perform 1 from public.schools as s where s.id=p_school_id for update;
 update schools_private.school_documents set state='archived',archived_at=now(),archived_by=auth.uid()
 where school_id=p_school_id and id=p_document_id and state='draft_metadata';
 if not found then raise exception 'Document unavailable or archived'; end if;
 perform schools_private.log_write(p_school_id,'document.metadata.archive',p_document_id);
end;
$$;
create function public.schools_archive_document(p_school_id uuid,p_document_id uuid) returns void
language sql volatile security invoker set search_path='' as $$
 select schools_private.archive_document(p_school_id,p_document_id);
$$;
revoke all on function schools_private.archive_document(uuid,uuid),public.schools_archive_document(uuid,uuid) from public,anon,authenticated;
grant execute on function schools_private.archive_document(uuid,uuid),public.schools_archive_document(uuid,uuid) to authenticated;

create function schools_private.list_documents(p_school_id uuid,p_include_archived boolean default false,p_limit integer default 30,p_offset integer default 0) returns table(id uuid,title text,kind text,extension text,state text,created_at timestamptz)
language plpgsql stable security definer set search_path='' as $$
begin
 perform schools_private.require_document_role(p_school_id,false);
 return query select d.id,d.title,d.kind,d.extension,d.state,d.created_at from schools_private.school_documents d
 where d.school_id=p_school_id and (coalesce(p_include_archived,false) or d.state='draft_metadata')
 order by d.created_at desc,d.id limit least(100,greatest(1,coalesce(p_limit,30))) offset greatest(0,coalesce(p_offset,0));
end;
$$;
create function public.schools_list_documents(p_school_id uuid,p_include_archived boolean default false,p_limit integer default 30,p_offset integer default 0) returns table(id uuid,title text,kind text,extension text,state text,created_at timestamptz)
language sql stable security invoker set search_path='' as $$
 select * from schools_private.list_documents(p_school_id,p_include_archived,p_limit,p_offset);
$$;
revoke all on function schools_private.list_documents(uuid,boolean,integer,integer),public.schools_list_documents(uuid,boolean,integer,integer) from public,anon,authenticated;
grant execute on function schools_private.list_documents(uuid,boolean,integer,integer),public.schools_list_documents(uuid,boolean,integer,integer) to authenticated;

create function schools_private.export_document_index(p_school_id uuid) returns table(id uuid,title text,kind text,extension text,state text,created_at timestamptz)
language plpgsql volatile security definer set search_path='' as $$
declare v_count integer; begin
 perform schools_private.require_document_role(p_school_id,true);
 perform 1 from public.schools as s where s.id=p_school_id for update;
 select count(*) into v_count from (select 1 from schools_private.school_documents d where d.school_id=p_school_id limit 501) scoped;
 if v_count>500 then raise exception 'This export supports at most 500 document entries'; end if;
 perform schools_private.log_write(p_school_id,'document.metadata.export',p_school_id);
 return query select d.id,d.title,d.kind,d.extension,d.state,d.created_at from schools_private.school_documents d
 where d.school_id=p_school_id order by d.created_at desc,d.id limit 500;
end;
$$;
create function public.schools_export_document_index(p_school_id uuid) returns table(id uuid,title text,kind text,extension text,state text,created_at timestamptz)
language sql volatile security invoker set search_path='' as $$
 select * from schools_private.export_document_index(p_school_id);
$$;
revoke all on function schools_private.export_document_index(uuid),public.schools_export_document_index(uuid) from public,anon,authenticated;
grant execute on function schools_private.export_document_index(uuid),public.schools_export_document_index(uuid) to authenticated;

create function schools_private.membership_audit(p_school_id uuid,p_limit integer default 30,p_offset integer default 0) returns table(occurred_at timestamptz,actor_id uuid,action text,target_id uuid)
language plpgsql stable security definer set search_path='' as $$
begin
 perform schools_private.require_document_role(p_school_id,true);
 return query select a.occurred_at,a.actor_id,a.action,a.target_id from schools_private.audit_log a
 where a.school_id=p_school_id and a.action like 'membership.%'
 order by a.occurred_at desc,a.id desc limit least(100,greatest(1,coalesce(p_limit,30))) offset greatest(0,coalesce(p_offset,0));
end;
$$;
create function public.schools_membership_audit(p_school_id uuid,p_limit integer default 30,p_offset integer default 0) returns table(occurred_at timestamptz,actor_id uuid,action text,target_id uuid)
language sql stable security invoker set search_path='' as $$
 select * from schools_private.membership_audit(p_school_id,p_limit,p_offset);
$$;
revoke all on function schools_private.membership_audit(uuid,integer,integer),public.schools_membership_audit(uuid,integer,integer) from public,anon,authenticated;
grant execute on function schools_private.membership_audit(uuid,integer,integer),public.schools_membership_audit(uuid,integer,integer) to authenticated;
commit;
