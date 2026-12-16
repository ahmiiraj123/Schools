begin;
insert into schools_private.result_card_pilot_branches values
('10000000-0000-0000-0000-000000000001','20000000-0000-0000-0000-000000000001',true);
set local role authenticated;
do $$
declare t uuid:='10000000-0000-0000-0000-000000000001'; a uuid:='30000000-0000-0000-0000-000000000001';
 u uuid:='40000000-0000-0000-0000-000000000001'; result jsonb;
begin
 perform set_config('request.jwt.claim.sub',u::text,true);
 perform set_config('request.jwt.claim.aal','aal1',true);
 begin perform public.schools_result_card_gate(t,a,'status');
 raise exception 'Allowed AAL1'; exception when insufficient_privilege then null; end;
 perform set_config('request.jwt.claim.aal','aal2',true);
 result:=public.schools_result_card_gate(t,a,'status');
 if result is distinct from '{"enabled":true,"stored":false}'::jsonb then raise exception 'Unexpected status %',result; end if;
 if public.schools_result_card_gate(t,'30000000-0000-0000-0000-000000000002','status') is distinct from '{"enabled":false,"stored":false}'::jsonb
  then raise exception 'Out-of-scope branch enabled'; end if;
 begin perform public.schools_result_card_gate('10000000-0000-0000-0000-000000000002',a,'status');
 raise exception 'Crossed tenant'; exception when insufficient_privilege then null; end;
 begin perform public.schools_result_card_reserve(t,a,u,'20000000-0000-0000-0000-000000000001',20,repeat('1',64));
 raise exception 'Browser can reserve'; exception when insufficient_privilege then null; end;
 perform set_config('request.jwt.claim.sub','40000000-0000-0000-0000-000000000002',true);
 begin perform public.schools_result_card_gate(t,a,'status');
 raise exception 'Manager outside pilot'; exception when insufficient_privilege then null; end;
end $$;

set local role service_role;
do $$
declare t uuid:='10000000-0000-0000-0000-000000000001'; a uuid:='30000000-0000-0000-0000-000000000001';
 u uuid:='40000000-0000-0000-0000-000000000001'; r jsonb;
begin
 r:=public.schools_result_card_reserve(t,a,u,'20000000-0000-0000-0000-000000000001',20,repeat('1',64));
 if r->>'code' is distinct from 'reserved' then raise exception 'Failed reservation'; end if;
 perform set_config('test.object',r->>'object_id',true);
 if public.schools_result_card_reserve(t,a,u,'20000000-0000-0000-0000-000000000001',20,repeat('2',64))->>'code' is distinct from 'exists' then raise exception 'Overwrite attempted'; end if;
 if public.schools_result_card_finish(t,a,u,current_setting('test.object')::uuid) is distinct from false then raise exception 'Finalized with missing storage object'; end if;
end $$;
reset role;
insert into storage.objects values('schools-admission-result-cards',
 '10000000-0000-0000-0000-000000000001/'||current_setting('test.object')||'.pdf','{"mimetype":"application/pdf","size":20}');
set local role authenticated;
do $$begin
 if (select count(*) from storage.objects)<>1 then raise exception 'Restrictive policy did not isolate dedicated bucket'; end if;
 begin insert into storage.objects values('schools-admission-result-cards','unauthorized.pdf','{}');
 raise exception 'Direct browser upload allowed'; exception when insufficient_privilege then null; end;
end $$;
set local role service_role;
do $$
declare t uuid:='10000000-0000-0000-0000-000000000001'; a uuid:='30000000-0000-0000-0000-000000000001';
 u uuid:='40000000-0000-0000-0000-000000000001'; obj uuid:=current_setting('test.object')::uuid;
begin
 if public.schools_result_card_finish(t,a,u,obj) is distinct from true then raise exception 'Did not accept exact storage metadata'; end if;
 if public.schools_result_card_download_meta(t,a,u)->>'object_id' is distinct from obj::text then raise exception 'Wrong download object'; end if;
end $$;
reset role;
update public.school_admissions set branch_id='20000000-0000-0000-0000-000000000002'
where school_id='10000000-0000-0000-0000-000000000001' and id='30000000-0000-0000-0000-000000000001';
-- Even if both branches are opted into the pilot, moving the application cannot move its original report.
insert into schools_private.result_card_pilot_branches values
('10000000-0000-0000-0000-000000000001','20000000-0000-0000-0000-000000000002',true);
set local role service_role;
do $$begin
 if public.schools_result_card_download_meta('10000000-0000-0000-0000-000000000001',
 '30000000-0000-0000-0000-000000000001','40000000-0000-0000-0000-000000000001') is not null then raise exception 'PDF crossed branch on application move'; end if;
end $$;
reset role;
do $$begin
 if (select count(*) from schools_private.audit_log)<>3 then raise exception 'Missing or unexpected audit events'; end if;
end $$;
rollback;
