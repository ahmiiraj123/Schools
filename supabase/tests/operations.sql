\set ON_ERROR_STOP on
begin;
insert into auth.users(id) values ('00000000-0000-0000-0000-000000000011'),('00000000-0000-0000-0000-000000000012'),('00000000-0000-0000-0000-000000000013');
insert into public.schools(id,name,slug,status) values ('00000000-0000-0000-0000-000000000001','A','ops-a','active'),('00000000-0000-0000-0000-000000000002','B','ops-b','active');
insert into public.school_memberships values ('00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000011','owner',true),('00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000012','parent',true),('00000000-0000-0000-0000-000000000002','00000000-0000-0000-0000-000000000013','student',true);
insert into public.school_branches(school_id,id,name) values ('00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000003','Main');
insert into public.school_announcements(school_id,id,title,body,audience) values ('00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000004','Parent notice','Text','parent'),('00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000005','Staff notice','Text','teacher');
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000011',true);
insert into public.school_announcements(school_id,title,body) values ('00000000-0000-0000-0000-000000000001','Everyone','Text');
insert into public.school_branch_preferences(school_id,branch_id,public_label) values ('00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000003','Reception');
update public.school_branch_preferences set public_label='Main reception';
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000012',true);
do $$ begin
 if (select count(*) from public.school_announcements) <> 2 then raise exception 'Parent visibility'; end if;
 if (select public_label from public.school_branch_preferences) is distinct from 'Main reception' then raise exception 'Branch visibility'; end if;
 begin insert into public.school_announcements(school_id,title,body) values ('00000000-0000-0000-0000-000000000001','Denied','Text'); raise exception 'Parent published'; exception when insufficient_privilege then null; end;
 begin insert into public.school_announcement_receipts(school_id,announcement_id) values ('00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000005'); raise exception 'Parent acknowledged staff-only'; exception when insufficient_privilege then null; end;
 update public.school_branch_preferences set public_label='Denied'; if found then raise exception 'Parent updated branch'; end if;
end $$;
insert into public.school_announcement_receipts(school_id,announcement_id) values ('00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000004');
do $$ begin if (select count(*) from public.school_announcement_receipts) <> 1 then raise exception 'Receipt not visible to reader'; end if; end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000011',true);
do $$ begin if exists(select 1 from public.school_announcement_receipts) then raise exception 'Receipt shared with another member'; end if; end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000013',true);
do $$ begin if exists(select 1 from public.school_announcements) or exists(select 1 from public.school_branch_preferences) then raise exception 'Cross-school leak'; end if; end $$;
set local role anon;
do $$ begin if has_table_privilege(current_user,'public.school_announcements','SELECT') then raise exception 'Anonymous read'; end if; end $$;
rollback;