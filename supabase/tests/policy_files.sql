\set ON_ERROR_STOP on
begin;
insert into auth.users(id) values ('00000000-0000-0000-0000-000000000051'),('00000000-0000-0000-0000-000000000052'),('00000000-0000-0000-0000-000000000053');
insert into schools_private.platform_operators values ('00000000-0000-0000-0000-000000000051');
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000051',true),set_config('request.jwt.claims','{"aal":"aal2"}',true);
select public.schools_create_school('Synthetic A','synthetic-policy-a','00000000-0000-0000-0000-000000000052','Main') as tid \gset
select public.schools_create_school('Synthetic B','synthetic-policy-b','00000000-0000-0000-0000-000000000052','Main') as other_tid \gset
select public.schools_set_status(:'tid','active');
select public.schools_set_status(:'other_tid','active');
do $$ begin
 begin perform public.schools_set_policy_file_feature(true);
 raise exception 'Unexpected unprovisioned enable' using errcode='23514'; exception when raise_exception then
 if sqlerrm <> 'Private PDF-only 5 MiB bucket is required' then raise; end if;
 end;
end $$;
reset role;
insert into storage.buckets values ('schools-private-documents',false,5242880,array['application/pdf']);
set local role authenticated;
select public.schools_set_policy_file_feature(true);
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000052',true);
select public.schools_upsert_membership(:'tid','00000000-0000-0000-0000-000000000053','student',true);
select public.schools_register_document(:'tid','Synthetic policy','policy','pdf') as did \gset
select public.schools_register_document(:'tid','Synthetic doc','other','pdf') as unsupported \gset
select set_config('test.tid',:'tid',true),set_config('test.did',:'did',true),set_config('test.other',:'other_tid',true),set_config('test.unsupported',:'unsupported',true);
do $$ declare t uuid:=current_setting('test.tid')::uuid; d uuid:=current_setting('test.did')::uuid; begin
 if not public.schools_policy_file_availability(t) then raise exception 'Availability disabled'; end if;
 if (select stored from public.schools_policy_file_statuses(t,array[d])) is distinct from false then raise exception 'Draft PDF status incorrect'; end if;
 if exists(select from public.schools_policy_file_statuses(t,array[current_setting('test.unsupported')::uuid])) then raise exception 'Unsupported status exposed'; end if;
 if exists(select from public.schools_policy_file_statuses(current_setting('test.other')::uuid,array[d])) then raise exception 'Cross-school document status exposed'; end if;
 begin perform public.schools_policy_file_statuses(t,array_fill(d,array[51])); raise exception 'Oversized batch allowed'; exception when invalid_parameter_value then null; end;
 if (select object_key from public.schools_policy_file_access(t,d,'upload')) <> t::text||'/'||d::text||'.pdf' then raise exception 'Bad key'; end if;
 begin perform public.schools_policy_file_access(current_setting('test.other')::uuid,d,'upload');
 raise exception 'Cross-school ID allowed' using errcode='23514'; exception when raise_exception then
 if sqlerrm <> 'Policy file not available' then raise; end if;
 end;
 begin perform public.schools_policy_file_access(t,current_setting('test.unsupported')::uuid,'upload');
 raise exception 'Unsupported category allowed' using errcode='23514'; exception when raise_exception then
 if sqlerrm <> 'Policy file not available' then raise; end if;
 end;
 begin perform public.schools_finalize_policy_file(t,d,'00000000-0000-0000-0000-000000000052',20,repeat('a',64)); raise exception 'Client finalize allowed'; exception when insufficient_privilege then null; end;
end $$;
reset role;
insert into storage.objects(bucket_id,name,metadata) values ('schools-private-documents',:'tid'||'/'||:'did'||'.pdf','{"size":20,"mimetype":"application/pdf"}');
set local role service_role;
select public.schools_finalize_policy_file(:'tid',:'did','00000000-0000-0000-0000-000000000052',20,repeat('a',64));
set local role authenticated;
do $$ declare t uuid:=current_setting('test.tid')::uuid; d uuid:=current_setting('test.did')::uuid; begin
 if (select stored from public.schools_policy_file_statuses(t,array[d])) is distinct from true then raise exception 'Stored PDF status incorrect'; end if;
 if (select file_bytes from public.schools_policy_file_access(t,d,'download')) <> 20 then raise exception 'Download missing'; end if;
 begin perform public.schools_policy_file_access(t,d,'upload');
 raise exception 'Replacement allowed' using errcode='23514'; exception when raise_exception then
 if sqlerrm <> 'Policy file not available' then raise; end if;
 end;
 if (select count(*) from storage.objects) <> 0 then raise exception 'Direct folder read'; end if;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000053',true);
do $$ begin
 begin perform public.schools_policy_file_access(current_setting('test.tid')::uuid,current_setting('test.did')::uuid,'download');
 raise exception 'Student download allowed'; exception when insufficient_privilege then null; end;
 begin perform public.schools_policy_file_statuses(current_setting('test.tid')::uuid,array[current_setting('test.did')::uuid]);
 raise exception 'Student status read allowed'; exception when insufficient_privilege then null; end;
end $$;
reset role;
update storage.buckets set public=true where id='schools-private-documents';
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000052',true);
do $$ begin
 if public.schools_policy_file_availability(current_setting('test.tid')::uuid) then raise exception 'Unsafe bucket enabled'; end if;
 if exists(select from public.schools_policy_file_statuses(current_setting('test.tid')::uuid,array[current_setting('test.did')::uuid])) then raise exception 'Unsafe bucket returned statuses'; end if;
end $$;
reset role;
do $$ begin
 if (select count(*) from schools_private.audit_log where action in ('document.policy_file.uploaded','document.policy_file.download_requested'))<>2 then raise exception 'Policy file audit missing'; end if;
end $$;
rollback;
