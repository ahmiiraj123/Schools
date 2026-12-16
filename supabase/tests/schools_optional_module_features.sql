begin;
do $test$
declare op uuid:=gen_random_uuid(); u uuid:=gen_random_uuid(); a uuid; b uuid; table_name text; n integer;
begin
 insert into auth.users(id) values(op),(u);
 insert into schools_private.platform_operators values(op);
 perform set_config('request.jwt.claims',jsonb_build_object('sub',op,'aal','aal2')::text,true);
 a:=public.schools_create_school_with_features('Optional A','optional-fixture-a',u,'Main','{"library":false}');
 b:=public.schools_create_school('Optional B','optional-fixture-b',u,'Main');
 perform public.schools_set_status(a,'active');
 perform public.schools_set_status(b,'active');
 if public.schools_feature_flags(b) is distinct from '{"library":true,"transport":true,"inventory":true,"visitors":true,"canteen":true,"hostel":true}'::jsonb then raise exception 'bad legacy defaults';end if;
 foreach table_name in array array['school_inventory_items','school_inventory_movements','school_visits','school_canteen_items','school_hostel_rooms','school_hostel_beds','school_hostel_occupancy'] loop
  execute format('insert into public.%I (school_id) values ($1),($2)',table_name) using a,b;
 end loop;
 perform public.schools_set_feature_flags(a,'{"inventory":false,"visitors":false,"canteen":false,"hostel":false}');
 if public.schools_feature_flags(a) is distinct from '{"library":false,"transport":true,"inventory":false,"visitors":false,"canteen":false,"hostel":false}'::jsonb then raise exception 'bad patch merge';end if;
 perform set_config('request.jwt.claims',jsonb_build_object('sub',u,'aal','aal2')::text,true);
 execute 'set local role authenticated';
 begin perform public.schools_set_feature_flags(a,'{"hostel":true}');raise exception 'tenant owner changed settings';exception when insufficient_privilege then null;end;
 foreach table_name in array array['school_inventory_items','school_inventory_movements','school_visits','school_canteen_items','school_hostel_rooms','school_hostel_beds','school_hostel_occupancy'] loop
  execute format('select count(*) from public.%I where school_id=$1',table_name) into n using a;
  if n<>0 then raise exception '% leaked disabled rows',table_name;end if;
  execute format('select count(*) from public.%I where school_id=$1',table_name) into n using b;
  if n<>1 then raise exception '% affected other tenant',table_name;end if;
  begin execute format('insert into public.%I(school_id)values($1)',table_name) using a;raise exception '% allowed write while disabled',table_name;exception when insufficient_privilege then null;end;
 end loop;
 execute 'reset role';
 foreach table_name in array array['school_inventory_items','school_inventory_movements','school_visits','school_canteen_items','school_hostel_rooms','school_hostel_beds','school_hostel_occupancy'] loop
  execute format('select count(*) from public.%I where school_id=$1',table_name) into n using a;
  if n<>1 then raise exception '% disabled rows lost',table_name;end if;
  begin execute format('update public.%I set fixture_value=1 where school_id=$1',table_name) using a;raise exception '% bypassed update gate',table_name;exception when insufficient_privilege then null;end;
  begin execute format('delete from public.%I where school_id=$1',table_name) using a;raise exception '% bypassed delete gate',table_name;exception when insufficient_privilege then null;end;
 end loop;
 perform set_config('request.jwt.claims',jsonb_build_object('sub',op,'aal','aal2')::text,true);
 perform public.schools_set_feature_flags(a,'{"inventory":true,"visitors":true,"canteen":true,"hostel":true}');
 perform set_config('request.jwt.claims',jsonb_build_object('sub',u,'aal','aal2')::text,true);
 execute 'set local role authenticated';
 foreach table_name in array array['school_inventory_items','school_inventory_movements','school_visits','school_canteen_items','school_hostel_rooms','school_hostel_beds','school_hostel_occupancy'] loop
  execute format('select count(*) from public.%I where school_id=$1',table_name) into n using a;
  if n<>1 then raise exception '% not restored',table_name;end if;
 end loop;
 execute 'reset role';
end $test$;
rollback;
