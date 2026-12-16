\set ON_ERROR_STOP on
begin;
insert into auth.users(id,email) values ('5a0efba1-8cfc-496e-a954-c4da42f91def','school-picker-operator-fixture@example.invalid'),('5a0efba1-8cfc-496e-a954-c4da42f91dee','school-picker-owner-fixture@example.invalid');
insert into schools_private.platform_operators(user_id) values ('5a0efba1-8cfc-496e-a954-c4da42f91def');
insert into public.schools(id,name,slug,status) select gen_random_uuid(),
 'Picker_Aq74 '||lpad(n::text,2,'0'),'picker-aq74-'||n,case (n%3) when 0 then 'active' when 1 then 'pending' else 'suspended' end from generate_series(1,33) n;
set local role authenticated;
do $$
begin
 perform set_config('request.jwt.claims','{"sub":"5a0efba1-8cfc-496e-a954-c4da42f91def","role":"authenticated","aal":"aal1"}',true);
 begin perform public.schools_platform_school_picker(); raise exception 'AAL1 operator bypass'; exception when insufficient_privilege then null; end;
 perform set_config('request.jwt.claims','{"sub":"5a0efba1-8cfc-496e-a954-c4da42f91dee","role":"authenticated","aal":"aal2"}',true);
 begin perform public.schools_platform_school_picker(); raise exception 'Nonoperator bypass'; exception when insufficient_privilege then null; end;
 perform set_config('request.jwt.claims','{"sub":"5a0efba1-8cfc-496e-a954-c4da42f91def","role":"authenticated","aal":"aal2"}',true);
 if (select count(*) from public.schools_platform_school_picker(' PiCKEr_AQ74 ',25,0))<>25 or
    (select count(*) from public.schools_platform_school_picker('picker_aq74',25,25))<>8 or
    (select count(distinct status) from public.schools_platform_school_picker('picker_aq74',50,0))<>3 or
    (select slug from public.schools_platform_school_picker('picker_aq74',1,25)) is distinct from 'picker-aq74-26' or
    (select name from public.schools_platform_school_picker('PICKER-AQ74-32')) is distinct from 'Picker_Aq74 32' or
    exists(select 1 from public.schools_platform_school_picker('picker%aq74')) then raise exception 'Search, literal match or pagination failed'; end if;
 begin perform public.schools_platform_school_picker('',51,0); raise exception 'Unbounded page'; exception when invalid_parameter_value then null; end;
end $$;
reset role;
select 'platform school picker passed' as result;
rollback;
