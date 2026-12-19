\set ON_ERROR_STOP on
create role anon;
create role authenticated;
create role service_role;
create schema schools_private;
create schema auth;
create type public.school_role as enum ('owner','teacher','administrator');
create table public.school_memberships(school_id uuid,user_id uuid,role public.school_role,active boolean not null,primary key(school_id,user_id,role));
create function auth.uid() returns uuid language sql stable as
 $$select nullif(current_setting('test.actor',true),'')::uuid$$;
create function auth.jwt() returns jsonb language sql stable as
 $$select jsonb_build_object('aal',current_setting('test.aal',true))$$;
create function schools_private.has_role(t uuid,roles public.school_role[]) returns boolean
 language sql stable security definer as $$
 select exists(select 1 from public.school_memberships m where m.school_id=t and m.role=any(roles) and m.user_id=auth.uid() and m.active)
 $$;
\ir ../supabase/migrations/20261219010000_schools_teacher_action_grants.sql
insert into public.school_memberships values
 ('10000000-0000-0000-0000-000000000001','20000000-0000-0000-0000-000000000001','owner',true),
 ('10000000-0000-0000-0000-000000000001','20000000-0000-0000-0000-000000000001','teacher',true),
 ('10000000-0000-0000-0000-000000000001','20000000-0000-0000-0000-000000000002','teacher',true),
 ('10000000-0000-0000-0000-000000000001','20000000-0000-0000-0000-000000000003','teacher',false),
 ('10000000-0000-0000-0000-000000000002','20000000-0000-0000-0000-000000000002','teacher',true),
 ('10000000-0000-0000-0000-000000000002','20000000-0000-0000-0000-000000000004','teacher',true);
do $$begin
 if has_function_privilege('anon','public.schools_my_teacher_actions(uuid)','EXECUTE')
  or has_function_privilege('authenticated','schools_private.lock_teacher_action_allowed(uuid,text)','EXECUTE')
  or has_function_privilege('authenticated','schools_private.teacher_action_allowed(uuid,text)','EXECUTE') then raise exception 'Private actions were exposed';end if;
end$$;
set role authenticated;
set test.actor='20000000-0000-0000-0000-000000000001';
set test.aal='aal1';
do $$
declare
 t uuid:='10000000-0000-0000-0000-000000000001'; u uuid:='20000000-0000-0000-0000-000000000002'; r jsonb;
begin
 r:=public.schools_teacher_action_grants(t,u);
 if jsonb_array_length(r->'actions')<>3 or exists(select from jsonb_array_elements(r->'actions') x where x->>'allowed'<>'false') then raise exception 'Invalid defaults';end if;
 begin
  perform public.schools_teacher_action_grants(t,u,'create_paper',true);
  raise exception 'Owner granted without MFA';
 exception when insufficient_privilege then null;
 end;
end;
$$;
set test.aal='aal2';
do $$
declare t uuid:='10000000-0000-0000-0000-000000000001'; u uuid:='20000000-0000-0000-0000-000000000002'; r jsonb;
begin
 begin
  perform public.schools_teacher_action_grants(t,'20000000-0000-0000-0000-000000000001','create_paper',true);
  raise exception 'Owner self-granted dual role';
 exception when insufficient_privilege then null;
 end;
 begin
  perform public.schools_teacher_action_grants(t,'20000000-0000-0000-0000-000000000003','create_paper',true);
  raise exception 'Inactive teacher granted';
 exception when insufficient_privilege then null;
 end;
 begin
  perform public.schools_teacher_action_grants(t,'20000000-0000-0000-0000-000000000004','create_paper',true);
  raise exception 'Cross-school target granted';
 exception when insufficient_privilege then null;
 end;
 begin
  perform public.schools_teacher_action_grants(t,u,'anything',true);
  raise exception 'Unregistered action granted';
 exception when invalid_parameter_value then null;
 end;
 r:=public.schools_teacher_action_grants(t,u,'create_paper',true);
 if r->'actions'->0->>'allowed' is distinct from 'true' then raise exception 'Grant missing';end if;
 perform public.schools_teacher_action_grants(t,u,'create_paper',true);
 perform public.schools_teacher_action_grants(t,u,'student_leave_decide',true);
 perform public.schools_teacher_action_grants(t,u,'student_leave_decide',false);
end;
$$;
set test.actor='20000000-0000-0000-0000-000000000002';
do $$
declare t uuid:='10000000-0000-0000-0000-000000000001'; u uuid:='20000000-0000-0000-0000-000000000002';
begin
 if public.schools_my_teacher_actions(t) is distinct from '["create_paper"]'::jsonb then raise exception 'Incorrect owner-granted actions';end if;
 if public.schools_my_teacher_actions('10000000-0000-0000-0000-000000000002') is distinct from '[]'::jsonb then raise exception 'Grant crossed schools';end if;
 begin
  perform public.schools_teacher_action_grants(t,u,'attendance_correct_locked',true);
  raise exception 'Teacher granted own action';
 exception when insufficient_privilege then null;
 end;
end;
$$;
reset role;
insert into schools_private.teacher_action_registry(action_key,label,description) values ('new_action','New action','New action without UI changes.');
set role authenticated;
set test.actor='20000000-0000-0000-0000-000000000001';
do $$begin
 if jsonb_array_length(public.schools_teacher_action_grants('10000000-0000-0000-0000-000000000001','20000000-0000-0000-0000-000000000002')->'actions')<>4 then
  raise exception 'New registry action did not automatically appear';end if;
end$$;
reset role;
update public.school_memberships set active=false
 where school_id='10000000-0000-0000-0000-000000000001' and user_id='20000000-0000-0000-0000-000000000002';
update public.school_memberships set active=true
 where school_id='10000000-0000-0000-0000-000000000001' and user_id='20000000-0000-0000-0000-000000000002';
set role authenticated;
set test.actor='20000000-0000-0000-0000-000000000002';
do $$begin
 if public.schools_my_teacher_actions('10000000-0000-0000-0000-000000000001') is distinct from '[]'::jsonb then
  raise exception 'Reactivation restored previous grants';end if;
end$$;
reset role;
do $$begin
 if (select count(*) from schools_private.teacher_action_grant_audit)<>4
  or not exists(select from schools_private.teacher_action_grant_audit where source='owner' and action_key='student_leave_decide' and previous_allowed and not new_allowed)
  or not exists(select from schools_private.teacher_action_grant_audit where source='membership_removed' and action_key='create_paper' and previous_allowed and not new_allowed)
 then raise exception 'Wrong audit state changes';end if;
end$$;
set test.actor='20000000-0000-0000-0000-000000000001';
select public.schools_teacher_action_grants('10000000-0000-0000-0000-000000000001','20000000-0000-0000-0000-000000000002','create_paper',true);
set test.actor='20000000-0000-0000-0000-000000000002';
do $$begin
 if not schools_private.lock_teacher_action_allowed('10000000-0000-0000-0000-000000000001','create_paper')
   or schools_private.lock_teacher_action_allowed('10000000-0000-0000-0000-000000000001','student_leave_decide')
   or schools_private.lock_teacher_action_allowed('10000000-0000-0000-0000-000000000002','create_paper')
 then raise exception 'Write-side permission mismatched scoped grants';end if;
end$$;
