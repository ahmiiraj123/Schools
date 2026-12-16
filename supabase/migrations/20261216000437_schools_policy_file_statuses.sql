begin;
create function schools_private.policy_file_statuses(p_school_id uuid,p_document_ids uuid[])
returns table(document_id uuid,stored boolean)
language plpgsql stable security definer set search_path='' as $$
begin
 perform schools_private.require_document_role(p_school_id,false);
 if not schools_private.policy_files_enabled() then return; end if;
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
create function public.schools_policy_file_statuses(p_school_id uuid,p_document_ids uuid[])
returns table(document_id uuid,stored boolean)
language sql stable security invoker set search_path='' as $$
 select * from schools_private.policy_file_statuses(p_school_id,p_document_ids);
$$;
revoke all on function schools_private.policy_file_statuses(uuid,uuid[]),public.schools_policy_file_statuses(uuid,uuid[]) from public,anon,authenticated;
grant execute on function schools_private.policy_file_statuses(uuid,uuid[]),public.schools_policy_file_statuses(uuid,uuid[]) to authenticated;
commit;
