\set ON_ERROR_STOP on
begin;
insert into auth.users(id,email) values ('01000000-0000-4000-8000-000000000010','operator@example.invalid'),('01000000-0000-4000-8000-000000000011','existing@example.invalid');
insert into schools_private.platform_operators values ('01000000-0000-4000-8000-000000000010');
insert into public.schools(id,name,slug,status) values
 ('01000000-0000-4000-8000-000000000001','First owner fixture','first-owner-fixture','pending'),
 ('01000000-0000-4000-8000-000000000002','Wrong scope fixture','wrong-scope-fixture','active'),
 ('01000000-0000-4000-8000-000000000003','Ambiguity fixture','ambiguity-fixture','active');
insert into public.schools(id,name,slug,status)
 select ('01000000-0000-4000-8000-0000000001'||lpad(n::text,2,'0'))::uuid,'Limiter fixture '||n,'limiter-fixture-'||n,'pending'
 from generate_series(1,9) n;
insert into public.school_memberships values
 ('01000000-0000-4000-8000-000000000002','01000000-0000-4000-8000-000000000011','owner',true);
set local role authenticated;
select set_config('request.jwt.claim.sub','01000000-0000-4000-8000-000000000010',true),set_config('request.jwt.claims','{"aal":"aal1"}',true);
do $$ begin
 begin perform public.schools_first_owner_invite_actor(); raise exception 'AAL1 accepted'; exception when insufficient_privilege then null; end;
end $$;
select set_config('request.jwt.claims','{"aal":"aal2"}',true);
do $$ begin
 if public.schools_first_owner_invite_actor()::text<>'01000000-0000-4000-8000-000000000010' then raise exception 'Operator identity wrong'; end if;
 begin perform public.schools_first_owner_invite_reserve('01000000-0000-4000-8000-000000000001','new@example.invalid','01000000-0000-4000-8000-000000000010'); raise exception 'Direct reserve allowed'; exception when insufficient_privilege then null; end;
 begin perform public.schools_first_owner_invite_finish('01000000-0000-4000-8000-000000000000','01000000-0000-4000-8000-000000000001',null); raise exception 'Direct finish allowed'; exception when insufficient_privilege then null; end;
end $$;
set local role service_role;
do $$begin
 if public.schools_first_owner_invite_reserve('01000000-0000-4000-8000-000000000001','existing@example.invalid','01000000-0000-4000-8000-000000000010')->>'code'<>'existing_account' then raise exception 'Existing Auth account accepted'; end if;
 if public.schools_first_owner_invite_reserve('01000000-0000-4000-8000-000000000002','new@example.invalid','01000000-0000-4000-8000-000000000010')->>'code'<>'owner_already_assigned' then raise exception 'Owner replacement accepted'; end if;
 if public.schools_first_owner_invite_reserve('01000000-0000-4000-8000-000000000001','new@example.invalid','01000000-0000-4000-8000-000000000011')->>'code'<>'not_authorized' then raise exception 'Unknown service actor accepted'; end if;
 begin perform 1 from schools_private.first_owner_invites; raise exception 'Direct service table exposure'; exception when insufficient_privilege then null; end;
end $$;
select public.schools_first_owner_invite_reserve('01000000-0000-4000-8000-000000000001','new@example.invalid','01000000-0000-4000-8000-000000000010')->>'request_id' as rid \gset
select public.schools_first_owner_invite_reserve('01000000-0000-4000-8000-000000000003','unknown@example.invalid','01000000-0000-4000-8000-000000000010')->>'request_id' as wrong \gset
select set_config('test.owner_invite_id',:'rid',true),set_config('test.owner_wrong_id',:'wrong',true);
reset role;
insert into auth.users(id,email,created_at,invited_at,raw_user_meta_data) values
 ('01000000-0000-4000-8000-000000000012','new@example.invalid',now(),now(),jsonb_build_object('schools_first_owner_nonce',:'rid')),
 ('01000000-0000-4000-8000-000000000013','unknown@example.invalid',now(),now(),'{}');
set local role service_role;
do $$ declare first_school uuid:='01000000-0000-4000-8000-000000000001';other_school uuid:='01000000-0000-4000-8000-000000000003';
 actor uuid:='01000000-0000-4000-8000-000000000010'; claimed uuid:='01000000-0000-4000-8000-000000000012';
 r uuid:=current_setting('test.owner_invite_id')::uuid;
begin
 if public.schools_first_owner_invite_reserve(first_school,'new@example.invalid',actor)->>'code'<>'invite_in_progress' then raise exception 'Duplicate dispatch not blocked'; end if;
 if public.schools_first_owner_invite_finish(r,other_school,claimed)->>'code'<>'invite_needs_review' then raise exception 'Wrong tenant commitment succeeded'; end if;
 if public.schools_first_owner_invite_finish(r,first_school,claimed)->>'code'<>'invite_requested' then raise exception 'First owner not committed'; end if;
 if public.schools_first_owner_invite_finish(r,first_school,claimed)->>'code'<>'invite_requested' then raise exception 'Commit retry not idempotent'; end if;
 if public.schools_first_owner_invite_reserve(first_school,'new@example.invalid',actor)->>'code'<>'invite_requested' then raise exception 'Request retry not idempotent'; end if;
 if public.schools_first_owner_invite_finish(current_setting('test.owner_wrong_id')::uuid,other_school,'01000000-0000-4000-8000-000000000013')->>'code'<>'invite_needs_review' then raise exception 'Non-invite account obtained role'; end if;
 if public.schools_first_owner_invite_reserve(other_school,'unknown@example.invalid',actor)->>'code'<>'invite_needs_review' then raise exception 'Ambiguous request may send again'; end if;
end $$;
do $$ declare n int; c text; actor uuid:='01000000-0000-4000-8000-000000000010'; begin
 for n in 1..9 loop
  c:=public.schools_first_owner_invite_reserve(('01000000-0000-4000-8000-0000000001'||lpad(n::text,2,'0'))::uuid,
    'limiter-'||n||'@example.invalid',actor)->>'code';
  if (n<=8 and c<>'reserved') or (n=9 and c<>'temporarily_unavailable') then raise exception 'Actor throttle mismatch at %: %',n,c; end if;
 end loop;
end $$;
reset role;
do $$begin
 if (select count(*) from public.school_memberships where school_id='01000000-0000-4000-8000-000000000001' and role='owner' and active)<>1
 or exists(select from public.school_memberships where school_id='01000000-0000-4000-8000-000000000003') then raise exception 'Unexpected grant'; end if;
 if (select count(*) from schools_private.audit_log where action='platform.owner.invite_requested')<>1 then raise exception 'Duplicate audit or lost audit'; end if;
end $$;
rollback;
