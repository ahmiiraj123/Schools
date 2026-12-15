\set ON_ERROR_STOP on
begin;
insert into auth.users(id) values ('00000000-0000-0000-0000-000000000031'),('00000000-0000-0000-0000-000000000032'),('00000000-0000-0000-0000-000000000033'),('00000000-0000-0000-0000-000000000034');
insert into schools_private.platform_operators values ('00000000-0000-0000-0000-000000000031');
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000031',true),set_config('request.jwt.claims','{"aal":"aal2"}',true);
select public.schools_create_school('Calendar A','calendar-a','00000000-0000-0000-0000-000000000032','Main') as tenant \gset
select public.schools_create_school('Calendar B','calendar-b','00000000-0000-0000-0000-000000000032','Main') as other \gset
select public.schools_set_status(:'tenant','active');
select public.schools_set_status(:'other','active');
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000032',true);
select public.schools_upsert_membership(:'tenant','00000000-0000-0000-0000-000000000033','administrator',true);
select public.schools_upsert_membership(:'tenant','00000000-0000-0000-0000-000000000034','student',true);
select public.schools_save_settings(:'tenant','Europe/London','gbp','en-GB','Calendar A','https://example.org/calendar');
select public.schools_save_settings(:'other','UTC','USD','en','Calendar B');
select public.schools_save_branch(:'tenant','West') as branch \gset
select public.schools_save_branch(:'tenant','West campus',:'branch');
select set_config('test.tenant',:'tenant',true),set_config('test.other',:'other',true);
do $$ begin
 begin perform public.schools_save_settings(current_setting('test.tenant')::uuid,'Europe/London','GBP','en','Test','javascript:alert(1)');
 raise exception 'Unsafe URL accepted'; exception when check_violation then null; end;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000033',true);
select public.schools_save_academic_year(:'tenant','2099-2100','2099-09-01','2100-07-31') as yr \gset
select public.schools_save_term(:'tenant',:'yr','Autumn','2099-09-01','2099-12-20') as term \gset
select public.schools_save_term(:'tenant',:'yr','Autumn term','2099-09-01','2099-12-15',:'term');
select set_config('test.yr',:'yr',true);
do $$ begin
 begin perform public.schools_save_branch(current_setting('test.tenant')::uuid,'Unauthorized branch');
 raise exception 'Administrator can edit branches'; exception when insufficient_privilege then null; end;
 begin perform public.schools_save_term(current_setting('test.other')::uuid,current_setting('test.yr')::uuid,'Cross tenant','2099-09-01','2099-12-01');
 raise exception 'Cross tenant term allowed'; exception when insufficient_privilege then null; end;
 begin perform public.schools_save_term(current_setting('test.tenant')::uuid,current_setting('test.yr')::uuid,'Overlap','2099-12-01','2099-12-31');
 raise exception 'Overlap allowed' using errcode='23514'; exception when raise_exception then
 if sqlerrm <> 'The term overlaps another term' then raise; end if;
 end;
 begin perform public.schools_save_academic_year(current_setting('test.tenant')::uuid,'Too short','2099-10-01','2100-07-31',current_setting('test.yr')::uuid);
 raise exception 'Excluded existing term' using errcode='23514'; exception when raise_exception then
 if sqlerrm <> 'Existing terms must stay within their academic year' then raise; end if;
 end;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000034',true);
do $$ begin
 if (select count(*) from public.school_settings) <> 1 or (select count(*) from public.school_terms) <> 1 then raise exception 'Tenant read restriction not working'; end if;
 if has_table_privilege(current_user,'public.school_settings','UPDATE') then raise exception 'Direct write privilege'; end if;
 begin perform public.schools_save_academic_year(current_setting('test.tenant')::uuid,'Student write','2101-01-01','2101-12-31');
 raise exception 'Student can add academic years'; exception when insufficient_privilege then null; end;
end $$;
reset role;
do $$ begin
 if (select count(*) from schools_private.audit_log where action in ('branch.save','term.save','settings.save','academic_year.save')) <> 7 then raise exception 'Expected audited calendar writes'; end if;
end $$;
rollback;
