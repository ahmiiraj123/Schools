do $$
declare t uuid:=gen_random_uuid(); other uuid:=gen_random_uuid(); owner_id uuid:=gen_random_uuid(); teacher uuid:=gen_random_uuid();
 peer uuid:=gen_random_uuid(); elsewhere uuid:=gen_random_uuid(); disabled uuid:=gen_random_uuid();
 hr uuid:=gen_random_uuid(); finance uuid:=gen_random_uuid(); principal uuid:=gen_random_uuid(); pupil uuid:=gen_random_uuid(); run_id uuid; result jsonb;
begin
 insert into auth.users(id,email,email_confirmed_at) values(owner_id,'owner@example.test',now()),(teacher,'working@example.test',now()),
  (peer,'peer@example.test',now()),(elsewhere,'elsewhere@example.test',now()),(disabled,'disabled@example.test',now()),(pupil,'pupil@example.test',now()),
  (hr,'hr@example.test',now()),(finance,'financial@example.test',now()),(principal,'principal@example.test',now());
 insert into public.schools values(t,'active'),(other,'active');
 insert into public.school_settings values(t,'PKR'),(other,'GBP');
 insert into public.school_memberships values(t,owner_id,'owner',true),(t,teacher,'teacher',true),(t,peer,'teacher',true),
  (other,elsewhere,'teacher',true),(t,disabled,'teacher',false),(t,pupil,'student',true),(t,hr,'hr_manager',true),(t,finance,'accountant',true),(t,principal,'principal',true);
 insert into public.school_staff_directory values(t,peer,'teacher','Named teacher');
 insert into public.school_payroll_runs(school_id,starts_on,ends_on,currency,status,approved_at)
  values(t,'2025-01-01','2025-01-31','PKR','approved',now()) returning id into run_id;
 insert into public.school_payroll_lines(school_id,run_id,employee_id,employee_name,gross_minor,deductions_minor)
  values(t,run_id,teacher,'Existing line',15000,1000);
 if has_function_privilege('anon','public.schools_teacher_pay_rule(uuid,uuid)','EXECUTE')
  or has_function_privilege('anon','public.schools_save_teacher_pay_rule(uuid,uuid,text,bigint,text)','EXECUTE')
  or has_table_privilege('authenticated','schools_private.teacher_pay_rules','SELECT') then raise exception 'Pay-rule grants too broad';end if;
 set local role authenticated;
 perform set_config('request.jwt.claim.sub',owner_id::text,true);
 result:=public.schools_teacher_pay_rule(t,teacher);
 if result->>'configured' is distinct from 'false' or result->>'rate_minor' is not null or result->>'basis' is not null
  or result->>'school_currency' is distinct from 'PKR' then raise exception 'Unexpected default rule %',result;end if;
 if (select count(*) from public.schools_teacher_pay_rule_options(t,''))<>2
  or (select display_name from public.schools_teacher_pay_rule_options(t,'named')) is distinct from 'Named teacher'
  or (select display_name from public.schools_teacher_pay_rule_options(t,'working')) is distinct from 'working@example.test' then
  raise exception 'Roster did not find exactly both active school teachers, including a teacher without a staff directory entry';end if;
 result:=public.schools_save_teacher_pay_rule(t,teacher,'per_day',125050,'pkr');
 if (result->>'rate_minor')::bigint is distinct from 125050::bigint or result->>'currency' is distinct from 'PKR'
  or result->>'basis' is distinct from 'per_day' or result->>'minor_digits' is distinct from '2' then raise exception 'Daily rule lost values %',result;end if;
 perform public.schools_save_teacher_pay_rule(t,teacher,'per_day',125050,'PKR');
 result:=public.schools_save_teacher_pay_rule(t,teacher,'per_period',1250,'jpy');
 if result->>'basis' is distinct from 'per_period' or result->>'minor_digits' is distinct from '0' then raise exception 'Period rule lost %',result;end if;
 if public.schools_teacher_pay_rule(t,peer)->>'configured' is distinct from 'false' then raise exception 'Peer rule was affected';end if;
 begin perform public.schools_save_teacher_pay_rule(t,teacher,'both',100,'PKR');raise exception 'Mixed basis accepted';exception when invalid_parameter_value then null;end;
 begin perform public.schools_save_teacher_pay_rule(t,teacher,'per_day',0,'PKR');raise exception 'Zero rate accepted';exception when invalid_parameter_value then null;end;
 begin perform public.schools_save_teacher_pay_rule(t,teacher,'per_day',100,'ZZZ');raise exception 'Unknown currency accepted';exception when invalid_parameter_value then null;end;
 begin perform public.schools_save_teacher_pay_rule(t,disabled,'per_day',100,'GBP');raise exception 'Inactive teacher accepted';exception when invalid_parameter_value then null;end;
 begin perform public.schools_save_teacher_pay_rule(t,elsewhere,'per_day',100,'GBP');raise exception 'Foreign teacher accepted';exception when invalid_parameter_value then null;end;
 begin perform public.schools_teacher_pay_rule(other,elsewhere);raise exception 'Foreign rate exposed';exception when insufficient_privilege then null;end;
 perform set_config('request.jwt.claim.sub',teacher::text,true);
 begin perform public.schools_teacher_pay_rule(t,teacher);raise exception 'Teacher-only can view rates';exception when insufficient_privilege then null;end;
 begin perform public.schools_teacher_pay_rule_options(t,'');raise exception 'Teacher-only can list pay-rule teachers';exception when insufficient_privilege then null;end;
 begin perform public.schools_save_teacher_pay_rule(t,teacher,'per_day',100,'GBP');raise exception 'Teacher altered rate';exception when insufficient_privilege then null;end;
 perform set_config('request.jwt.claim.sub',principal::text,true);
 begin perform public.schools_teacher_pay_rule(t,teacher);raise exception 'Non-payroll leader views pay rule';exception when insufficient_privilege then null;end;
 perform set_config('request.jwt.claim.sub',hr::text,true);
 if public.schools_teacher_pay_rule(t,teacher)->>'basis' is distinct from 'per_period' then raise exception 'HR payroll access missing';end if;
 perform set_config('request.jwt.claim.sub',finance::text,true);
 perform public.schools_save_teacher_pay_rule(t,peer,'per_day',100,'GBP');
 reset role;
 if (select count(*) from public.school_payroll_runs where school_id=t)<>1 or
   (select count(*) from public.school_payroll_lines where school_id=t)<>1 or
   not exists(select from public.school_payroll_lines l where l.school_id=t and l.employee_id=teacher
     and l.gross_minor=15000 and l.deductions_minor=1000 and l.net_minor=14000) then raise exception 'Existing payroll changed';end if;
 if (select count(*) from schools_private.audit_log where school_id=t and action='payroll.teacher_pay_rule_saved')<>3 then raise exception 'Expected only changes audited';end if;
end $$;
