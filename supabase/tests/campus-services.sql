\set ON_ERROR_STOP on
begin;
insert into auth.users(id) values ('30000000-0000-0000-0000-000000000011'),('30000000-0000-0000-0000-000000000012'),('30000000-0000-0000-0000-000000000013');
insert into public.schools(id,name,slug,status) values ('30000000-0000-0000-0000-000000000001','A','campus-a','active'),('30000000-0000-0000-0000-000000000002','B','campus-b','active');
insert into public.school_memberships values ('30000000-0000-0000-0000-000000000001','30000000-0000-0000-0000-000000000011','administrator',true),('30000000-0000-0000-0000-000000000001','30000000-0000-0000-0000-000000000012','student',true),('30000000-0000-0000-0000-000000000002','30000000-0000-0000-0000-000000000013','owner',true);
insert into public.school_branches(school_id,id,name) values ('30000000-0000-0000-0000-000000000001','30000000-0000-0000-0000-000000000003','Fixture branch');
insert into public.school_classes(school_id,id,branch_id,name,academic_year) values ('30000000-0000-0000-0000-000000000001','30000000-0000-0000-0000-000000000004','30000000-0000-0000-0000-000000000003','Class','2099');
insert into public.school_students(school_id,id,class_id,student_number,display_name) values ('30000000-0000-0000-0000-000000000001','30000000-0000-0000-0000-000000000005','30000000-0000-0000-0000-000000000004','1','Fixture 1'),('30000000-0000-0000-0000-000000000001','30000000-0000-0000-0000-000000000006','30000000-0000-0000-0000-000000000004','2','Fixture 2');
set local role authenticated;
select set_config('request.jwt.claim.sub','30000000-0000-0000-0000-000000000011',true);
insert into public.school_hostel_rooms(school_id,branch_id,room_label) values ('30000000-0000-0000-0000-000000000001','30000000-0000-0000-0000-000000000003','Room 1');
insert into public.school_hostel_beds(school_id,room_id,bed_label) select school_id,id,k from public.school_hostel_rooms cross join (values ('A'),('B')) v(k);
insert into public.school_hostel_occupancy(school_id,bed_id,student_id) select school_id,id,'30000000-0000-0000-0000-000000000005' from public.school_hostel_beds where bed_label='A';
do $$ begin
 begin insert into public.school_hostel_occupancy(school_id,bed_id,student_id) select school_id,id,'30000000-0000-0000-0000-000000000006' from public.school_hostel_beds where bed_label='A';raise exception 'Overbooked bed';exception when unique_violation then null;end;
 begin insert into public.school_hostel_occupancy(school_id,bed_id,student_id) select school_id,id,'30000000-0000-0000-0000-000000000005' from public.school_hostel_beds where bed_label='B';raise exception 'Double allocation';exception when unique_violation then null;end;
end $$;
update public.school_hostel_occupancy set release_bed=true;
insert into public.school_hostel_occupancy(school_id,bed_id,student_id) select school_id,id,'30000000-0000-0000-0000-000000000006' from public.school_hostel_beds where bed_label='A';
do $$ begin if (select max(left_at) from public.school_hostel_occupancy)>(select max(arrived_at) from public.school_hostel_occupancy) then raise exception 'History overlap';end if;end $$;
insert into public.school_canteen_items(school_id,branch_id,label,meal,serving_date,price_minor,currency) values ('30000000-0000-0000-0000-000000000001','30000000-0000-0000-0000-000000000003','Fixture lunch','lunch','2099-01-01',325,'GBP'),('30000000-0000-0000-0000-000000000001','30000000-0000-0000-0000-000000000003','Unavailable','lunch','2099-01-01',400,'GBP');
update public.school_canteen_items set active=false where label='Unavailable';
select set_config('request.jwt.claim.sub','30000000-0000-0000-0000-000000000012',true);
do $$ begin
 if (select label from public.school_canteen_items) is distinct from 'Fixture lunch' or exists(select 1 from public.school_hostel_occupancy) then raise exception 'Student visibility broken';end if;
 update public.school_canteen_items set price_minor=1;if found then raise exception 'Student wrote price';end if;
end $$;
select set_config('request.jwt.claim.sub','30000000-0000-0000-0000-000000000013',true);
do $$ begin if exists(select 1 from public.school_canteen_items) or exists(select 1 from public.school_hostel_occupancy) then raise exception 'Cross-school leak';end if;end $$;
rollback;