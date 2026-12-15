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
 ('00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000015','driver',true);
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000011',true);
do $$
declare a uuid := '00000000-0000-0000-0000-000000000001'; b uuid := '00000000-0000-0000-0000-000000000002';
 d uuid := '00000000-0000-0000-0000-000000000015'; s uuid := '00000000-0000-0000-0000-000000000003'; u uuid := '00000000-0000-0000-0000-000000000004'; r uuid; r2 uuid; st uuid; other uuid;
begin
 r:=public.schools_transport_add_route(a,'Synthetic route','Demo vehicle',1,d);
 r2:=public.schools_transport_add_route(a,'Unassigned route','Another vehicle',2,null);
 st:=public.schools_transport_add_stop(a,r,'Demo stop',1);
 perform public.schools_transport_add_stop(a,r,'Unallocated stop',2);
 other:=public.schools_transport_add_stop(a,r2,'Other route stop',1);
 begin perform public.schools_transport_add_route(b,'Foreign route','Vehicle',1,null); raise exception 'Unauthorized'; exception when insufficient_privilege then null; end;
 begin perform public.schools_transport_assign(a,r,other,s); raise exception 'Foreign stop allowed'; exception when foreign_key_violation then null; end;
 perform public.schools_transport_assign(a,r,st,s);
 begin perform public.schools_transport_assign(a,r,st,u); raise exception 'Capacity bypassed'; exception when invalid_parameter_value then null; end;
 begin perform public.schools_transport_assign(a,r2,other,s); raise exception 'Duplicate student accepted'; exception when unique_violation then null; end;
 perform public.schools_transport_unassign(a,r,s);
 perform public.schools_transport_assign(a,r,st,s);
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000015',true);
do $$ begin
 if (select count(id) from public.school_transport_routes)<>1 then raise exception 'Driver route scope failed'; end if;
 if (select count(*) from public.school_transport_stops)<>2 then raise exception 'Driver stop scope failed'; end if;
 if (select count(*) from public.school_transport_allocations)<>1 then raise exception 'Driver allocation scope failed'; end if;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000013',true);
do $$ begin
 if (select count(id) from public.school_transport_routes)<>1 then raise exception 'Guardian route scope failed'; end if;
 if (select count(*) from public.school_transport_stops)<>1 then raise exception 'Guardian stop scope failed'; end if;
 if (select count(*) from public.school_transport_allocations)<>1 then raise exception 'Guardian allocation scope failed'; end if;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000012',true);
do $$ begin if (select count(id) from public.school_transport_routes)<>0 then raise exception 'Unrelated teacher sees routes'; end if; end $$;
set local role anon;
do $$ begin if has_column_privilege(current_user,'public.school_transport_routes','id','select') then raise exception 'Anonymous sees routes'; end if; end $$;
rollback;
