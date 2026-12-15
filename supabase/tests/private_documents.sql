\set ON_ERROR_STOP on
begin;
insert into auth.users(id) values ('00000000-0000-0000-0000-000000000041'),('00000000-0000-0000-0000-000000000042'),('00000000-0000-0000-0000-000000000043'),('00000000-0000-0000-0000-000000000044');
insert into schools_private.platform_operators values ('00000000-0000-0000-0000-000000000041');
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000041',true);
select set_config('request.jwt.claims','{"aal":"aal2"}',true);
select public.schools_create_school('Synthetic A','synthetic-doc-a','00000000-0000-0000-0000-000000000042','Main') as tid \gset
select public.schools_create_school('Synthetic B','synthetic-doc-b','00000000-0000-0000-0000-000000000042','Main') as other \gset
select public.schools_set_status(:'tid','active');
select public.schools_set_status(:'other','active');
select set_config('test.tid',:'tid',true),set_config('test.other',:'other',true);
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000042',true);
select public.schools_upsert_membership(:'tid','00000000-0000-0000-0000-000000000043','administrator',true);
select public.schools_upsert_membership(:'tid','00000000-0000-0000-0000-000000000044','student',true);
select public.schools_register_document(:'other','Other synthetic metadata','policy','pdf');
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000043',true);
select public.schools_register_document(:'tid','Synthetic policy','policy','pdf') as document \gset
select public.schools_archive_document(:'tid',:'document');
do $$ declare t uuid:=current_setting('test.tid')::uuid; ot uuid:=current_setting('test.other')::uuid; begin
 if (select count(*) from public.schools_list_documents(t)) <> 0 or (select count(*) from public.schools_list_documents(t,true)) <> 1 then raise exception 'Archive scope'; end if;
 begin perform public.schools_list_documents(ot); raise exception 'Cross-school metadata read'; exception when insufficient_privilege then null; end;
 begin perform public.schools_export_document_index(t); raise exception 'Administrator export allowed'; exception when insufficient_privilege then null; end;
 begin perform public.schools_membership_audit(t); raise exception 'Administrator audit access'; exception when insufficient_privilege then null; end;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000044',true);
do $$ begin
 begin perform public.schools_list_documents(current_setting('test.tid')::uuid); raise exception 'Student metadata read'; exception when insufficient_privilege then null; end;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000042',true);
do $$ declare t uuid:=current_setting('test.tid')::uuid; begin
 if (select count(*) from public.schools_export_document_index(t)) <> 1 or (select count(*) from public.schools_membership_audit(t)) <> 2 then raise exception 'Owner audit/export'; end if;
end $$;
reset role;
insert into storage.objects(bucket_id,name) values ('schools-private-documents','private-test-file'),('other-bucket','control');
set local role authenticated;
do $$ begin
 if (select count(*) from storage.objects) <> 1 then raise exception 'Storage restrictive policy not enforced'; end if;
 begin insert into storage.objects(bucket_id,name) values ('schools-private-documents','must-fail'); raise exception 'Direct Storage insert allowed'; exception when insufficient_privilege then null; end;
end $$;
reset role;
do $$ begin
 if (select count(*) from schools_private.audit_log where action in ('document.metadata.archive','document.metadata.export','document.metadata.register'))<>4 then raise exception 'Metadata event missing'; end if;
end $$;
rollback;
