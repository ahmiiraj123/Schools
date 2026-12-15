\set ON_ERROR_STOP on
begin;
insert into auth.users(id) values ('20000000-0000-0000-0000-000000000011'),('20000000-0000-0000-0000-000000000012'),('20000000-0000-0000-0000-000000000013');
insert into public.schools(id,name,slug,status) values ('20000000-0000-0000-0000-000000000001','A','inventory-a','active'),('20000000-0000-0000-0000-000000000002','B','inventory-b','active');
insert into public.school_branches(school_id,id,name) values ('20000000-0000-0000-0000-000000000001','20000000-0000-0000-0000-000000000003','Fixture branch');
insert into public.school_memberships values ('20000000-0000-0000-0000-000000000001','20000000-0000-0000-0000-000000000011','owner',true),('20000000-0000-0000-0000-000000000001','20000000-0000-0000-0000-000000000012','receptionist',true),('20000000-0000-0000-0000-000000000002','20000000-0000-0000-0000-000000000013','owner',true);
set local role authenticated;
select set_config('request.jwt.claim.sub','20000000-0000-0000-0000-000000000011',true);
insert into public.school_inventory_items(school_id,branch_id,sku,label) values ('20000000-0000-0000-0000-000000000001','20000000-0000-0000-0000-000000000003','PAPER','Fixture paper');
insert into public.school_inventory_movements(school_id,id,item_id,delta,reason) select school_id,'20000000-0000-0000-0000-000000000004',id,10,'delivery' from public.school_inventory_items;
insert into public.school_inventory_movements(school_id,id,item_id,delta,reason) select school_id,'20000000-0000-0000-0000-000000000005',id,-3,'issued' from public.school_inventory_items;
do $$ begin
 if (select quantity from public.school_inventory_items) is distinct from 7 then raise exception 'Wrong stock balance'; end if;
 begin insert into public.school_inventory_movements(school_id,id,item_id,delta,reason) select school_id,'20000000-0000-0000-0000-000000000006',id,-9,'issued' from public.school_inventory_items;raise exception 'Stock negative';exception when check_violation then null;end;
 begin insert into public.school_inventory_movements(school_id,id,item_id,delta,reason) select school_id,'20000000-0000-0000-0000-000000000004',id,10,'delivery' from public.school_inventory_items;raise exception 'Duplicate movement';exception when unique_violation then null;end;
 begin update public.school_inventory_items set quantity=100;raise exception 'Direct adjustment allowed';exception when insufficient_privilege then null;end;
 if (select quantity from public.school_inventory_items) is distinct from 7 or (select count(*) from public.school_inventory_movements)<>2 then raise exception 'Rollback or idempotency broken'; end if;
end $$;
select set_config('request.jwt.claim.sub','20000000-0000-0000-0000-000000000012',true);
insert into public.school_visits(school_id,branch_id,visitor_label,purpose) values ('20000000-0000-0000-0000-000000000001','20000000-0000-0000-0000-000000000003','Fixture visitor alias','meeting');
update public.school_visits set mark_checkout=true;
do $$ begin if not exists(select 1 from public.school_visits where checked_out_by=auth.uid() and checked_out_at is not null) then raise exception 'Checkout audit missing';end if;
 update public.school_visits set mark_checkout=true;if found then raise exception 'Duplicate checkout';end if;
 if exists(select 1 from public.school_inventory_items) then raise exception 'Reception stock leak';end if;
end $$;
select set_config('request.jwt.claim.sub','20000000-0000-0000-0000-000000000013',true);
do $$ begin if exists(select 1 from public.school_visits) or exists(select 1 from public.school_inventory_items) or exists(select 1 from public.school_inventory_movements) then raise exception 'Cross-school leak';end if;end $$;
rollback;