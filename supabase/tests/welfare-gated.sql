\set ON_ERROR_STOP on
begin;
insert into auth.users(id) values ('40000000-0000-0000-0000-000000000011'),('40000000-0000-0000-0000-000000000012'),('40000000-0000-0000-0000-000000000013');
insert into public.schools(id,name,slug,status) values ('40000000-0000-0000-0000-000000000001','A','welfare-a','active'),('40000000-0000-0000-0000-000000000002','B','welfare-b','active');
insert into public.school_memberships values ('40000000-0000-0000-0000-000000000001','40000000-0000-0000-0000-000000000011','nurse',true),('40000000-0000-0000-0000-000000000001','40000000-0000-0000-0000-000000000012','owner',true),('40000000-0000-0000-0000-000000000001','40000000-0000-0000-0000-000000000013','nurse',true);
insert into public.school_branches(school_id,id,name) values ('40000000-0000-0000-0000-000000000001','40000000-0000-0000-0000-000000000003','Fixture branch');
insert into public.school_classes(school_id,id,branch_id,name,academic_year) values ('40000000-0000-0000-0000-000000000001','40000000-0000-0000-0000-000000000004','40000000-0000-0000-0000-000000000003','Class','2099');
insert into public.school_students(school_id,id,class_id,student_number,display_name) values ('40000000-0000-0000-0000-000000000001','40000000-0000-0000-0000-000000000005','40000000-0000-0000-0000-000000000004','1','Synthetic Student');
insert into schools_private.welfare_assignments values ('40000000-0000-0000-0000-000000000001','40000000-0000-0000-0000-000000000005','40000000-0000-0000-0000-000000000011',now()+interval '1 day');
set local role authenticated;
select set_config('request.jwt.claim.sub','40000000-0000-0000-0000-000000000011',true);
do $$ begin if public.schools_welfare_context('40000000-0000-0000-0000-000000000001')->>'enabled' is distinct from 'false' then raise exception 'Must default disabled';end if;end $$;
reset role;
insert into schools_private.welfare_enrollment values ('40000000-0000-0000-0000-000000000001',true,now(),now()+interval '1 day');
set local role authenticated;
do $$ begin
 if jsonb_array_length(public.schools_welfare_context('40000000-0000-0000-0000-000000000001')->'roster')<>1 then raise exception 'Expected one assigned student';end if;
 if public.schools_welfare_context('40000000-0000-0000-0000-000000000002')->>'enabled' is distinct from 'false' then raise exception 'Cross-school access';end if;
end $$;
insert into public.school_welfare_followups(school_id,student_id,follow_up_on) values ('40000000-0000-0000-0000-000000000001','40000000-0000-0000-0000-000000000005',current_date+1);
select set_config('request.jwt.claim.sub','40000000-0000-0000-0000-000000000012',true);
do $$ begin
 if exists(select 1 from public.school_welfare_followups) then raise exception 'Owner leaked follow-up';end if;
 begin update schools_private.welfare_enrollment set enabled=false;raise exception 'API modified enrollment';exception when insufficient_privilege then null;end;
end $$;
select set_config('request.jwt.claim.sub','40000000-0000-0000-0000-000000000013',true);
do $$ begin if jsonb_array_length(public.schools_welfare_context('40000000-0000-0000-0000-000000000001')->'roster')<>0 or exists(select 1 from public.school_welfare_followups) then raise exception 'Unassigned nurse leak';end if;end $$;
select set_config('request.jwt.claim.sub','40000000-0000-0000-0000-000000000011',true);
update public.school_welfare_followups set close_request=true;
do $$ begin if not exists(select 1 from public.school_welfare_followups where closed_by=auth.uid() and closed_at is not null) then raise exception 'Closure audit absent';end if;end $$;
reset role;
update schools_private.welfare_enrollment set review_due=now()-interval '1 day',approved_at=now()-interval '2 days';
set local role authenticated;
do $$ begin if exists(select 1 from public.school_welfare_followups) then raise exception 'Expired enrollment still reads';end if;end $$;
rollback;