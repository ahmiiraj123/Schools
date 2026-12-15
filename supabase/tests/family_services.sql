\set ON_ERROR_STOP on
begin;
insert into auth.users(id) values ('00000000-0000-0000-0000-000000000011'),('00000000-0000-0000-0000-000000000012'),('00000000-0000-0000-0000-000000000013'),('00000000-0000-0000-0000-000000000014'),('00000000-0000-0000-0000-000000000015');
insert into public.schools(id,name,slug,status) values ('00000000-0000-0000-0000-000000000001','Synthetic A','synthetic-a','active'), ('00000000-0000-0000-0000-000000000002','Synthetic B','synthetic-b','active');
insert into public.school_branches(school_id,id,name) values ('00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000003','Demo'),('00000000-0000-0000-0000-000000000002','00000000-0000-0000-0000-000000000003','Demo');
insert into public.school_classes(school_id,id,branch_id,name,academic_year) values ('00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000003','00000000-0000-0000-0000-000000000003','Test A','2099'),('00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000004','00000000-0000-0000-0000-000000000003','Test B','2099'),('00000000-0000-0000-0000-000000000002','00000000-0000-0000-0000-000000000003','00000000-0000-0000-0000-000000000003','Test C','2099');
insert into public.school_students(school_id,id,class_id,user_id,student_number,display_name) values ('00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000003','00000000-0000-0000-0000-000000000003','00000000-0000-0000-0000-000000000014','1','Synthetic 1'),('00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000004','00000000-0000-0000-0000-000000000004',null,'2','Synthetic 2'),('00000000-0000-0000-0000-000000000002','00000000-0000-0000-0000-000000000003','00000000-0000-0000-0000-000000000003',null,'1','Synthetic 3');
insert into public.school_memberships values ('00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000011','owner',true),('00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000012','teacher',true),('00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000013','parent',true),('00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000014','student',true),('00000000-0000-0000-0000-000000000002','00000000-0000-0000-0000-000000000015','owner',false);
insert into schools_private.teacher_classes values ('00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000003','00000000-0000-0000-0000-000000000012');
insert into schools_private.guardians values ('00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000003','00000000-0000-0000-0000-000000000013',now());
insert into public.school_admissions(school_id,branch_id,applicant_name) values ('00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000003','Demo'),('00000000-0000-0000-0000-000000000002','00000000-0000-0000-0000-000000000003','Demo');
insert into public.school_attendance values ('00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000003','2099-01-01','present'),('00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000004','2099-01-01','present'),('00000000-0000-0000-0000-000000000002','00000000-0000-0000-0000-000000000003','2099-01-01','present');

insert into public.school_memberships values
 ('00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000015','parent',true);
insert into schools_private.guardians values
 ('00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000003','00000000-0000-0000-0000-000000000015',now());
set local role authenticated;
do $$
declare a uuid:='00000000-0000-0000-0000-000000000001'; b uuid:='00000000-0000-0000-0000-000000000002'; s uuid:='00000000-0000-0000-0000-000000000003'; u uuid:='00000000-0000-0000-0000-000000000004'; g uuid:='00000000-0000-0000-0000-000000000013'; g2 uuid:='00000000-0000-0000-0000-000000000015'; teacher uuid:='00000000-0000-0000-0000-000000000012'; owner uuid:='00000000-0000-0000-0000-000000000011'; at_slot timestamptz:=date_trunc('hour',now())+interval '24 hours'; m1 uuid; m2 uuid; ticket uuid;
begin
 perform set_config('request.jwt.claim.sub',g::text,true);
 m1:=public.schools_family_request_meeting(a,s,teacher,at_slot);
 ticket:=public.schools_family_open_ticket(a,'Fictional feedback','feedback');
 begin perform public.schools_family_request_meeting(a,u,teacher,at_slot); raise exception 'Unlinked child permitted'; exception when insufficient_privilege then null; end;
 begin perform public.schools_family_open_ticket(b,'Cross-tenant','support'); raise exception 'Other tenant support permitted'; exception when insufficient_privilege then null; end;
 begin perform public.schools_family_respond_meeting(a,m1,true); raise exception 'Guardian responded'; exception when insufficient_privilege then null; end;
 perform set_config('request.jwt.claim.sub',g2::text,true);
 if (select count(*) from public.school_family_appointments)<>0 then raise exception 'Other guardian sees private meeting'; end if;
 if (select count(*) from public.school_support_tickets)<>0 then raise exception 'Other requester sees ticket'; end if;
 m2:=public.schools_family_request_meeting(a,s,teacher,at_slot);
 perform set_config('request.jwt.claim.sub',teacher::text,true);
 perform public.schools_family_respond_meeting(a,m1,true);
 begin perform public.schools_family_respond_meeting(a,m2,true); raise exception 'Time collision accepted'; exception when unique_violation then null; end;
 if (select status from public.school_family_appointments where id=m2)<>'requested' then raise exception 'Rejected collision changed state'; end if;
 perform set_config('request.jwt.claim.sub',g::text,true);
 perform public.schools_family_cancel_meeting(a,m1);
 perform set_config('request.jwt.claim.sub',teacher::text,true);
 perform public.schools_family_respond_meeting(a,m2,true);
 perform set_config('request.jwt.claim.sub',owner::text,true);
 perform public.schools_family_resolve_ticket(a,ticket);
 perform set_config('request.jwt.claim.sub',g::text,true);
 if (select status from public.school_support_tickets where id=ticket)<>'resolved' then raise exception 'Requester does not see resolved status'; end if;
end $$;
set local role anon;
do $$ begin
 if has_table_privilege(current_user,'public.school_family_appointments','select') or has_table_privilege(current_user,'public.school_support_tickets','select')
 then raise exception 'Anonymous can read protected family data'; end if;
end $$;
rollback;
