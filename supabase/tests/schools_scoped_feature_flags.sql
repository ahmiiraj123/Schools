-- Run as postgres only in a disposable Schools schema with all migrations applied.
begin;
do $test$
declare
 op uuid:=gen_random_uuid(); member_id uuid:=gen_random_uuid(); unrelated uuid:=gen_random_uuid();
 a uuid; b uuid; old uuid; fixture_slug text:='flags-'||left(op::text,8);
begin
 insert into auth.users(id,email,aud,role) select u,u::text||'@example.invalid','authenticated','authenticated'
   from unnest(array[op,member_id,unrelated]) u;
 insert into schools_private.platform_operators(user_id) values(op);
 perform set_config('request.jwt.claims',jsonb_build_object('sub',op,'aal','aal1')::text,true);
 begin
  perform public.schools_create_school_with_features('Denied',fixture_slug||'-denied',null,'Main','{}');
  raise exception 'AAL1 create allowed';
 exception when insufficient_privilege then null; end;
 perform set_config('request.jwt.claims',jsonb_build_object('sub',op,'aal','aal2')::text,true);
 a:=public.schools_create_school_with_features('Flags fixture A',fixture_slug||'-a',member_id,'Main','{"library":false,"transport":true}');
 b:=public.schools_create_school_with_features('Flags fixture B',fixture_slug||'-b',null,'Main','{"transport":false}');
 old:=public.schools_create_school('Compatibility fixture',fixture_slug||'-legacy',null,'Main');
 begin
  perform public.schools_create_school_with_features('Invalid',fixture_slug||'-invalid',null,'Main','{"extra":true}');
  raise exception 'Unsupported flag allowed';
 exception when invalid_parameter_value then null; end;
 if exists(select 1 from public.schools where schools.slug = (fixture_slug||'-invalid')) then raise exception 'Partial school committed'; end if;
 if public.schools_feature_flags(a) is distinct from '{"library":false,"transport":true}'::jsonb
   or public.schools_feature_flags(b) is distinct from '{"library":true,"transport":false}'::jsonb
   or public.schools_feature_flags(old) is distinct from '{"library":true,"transport":true}'::jsonb then
   raise exception 'Incorrect flags/defaults';
 end if;
 perform public.schools_set_status(a,'active');
 perform public.schools_set_status(b,'active');
 insert into public.school_library_titles(school_id,title) values(b,'Enabled title');
 insert into public.school_transport_routes(school_id,name,vehicle_label,capacity) values(a,'Enabled route','Fixture',10);
 begin
  insert into public.school_library_titles(school_id,title) values(a,'Disabled title');
  raise exception 'Library write bypass';
 exception when insufficient_privilege then null; end;
 begin
  insert into public.school_transport_routes(school_id,name,vehicle_label,capacity) values(b,'Disabled route','Fixture',10);
  raise exception 'Transport write bypass';
 exception when insufficient_privilege then null; end;
 perform set_config('request.jwt.claims',jsonb_build_object('sub',member_id,'aal','aal2')::text,true);
 if (public.schools_feature_flags(a)->>'library')::boolean then raise exception 'Wrong member flags'; end if;
 begin
  perform public.schools_set_feature_flags(a,'{"library":true}');
  raise exception 'Tenant member changed flags';
 exception when insufficient_privilege then null; end;
 begin
  perform public.schools_feature_flags(b);
  raise exception 'Cross-tenant flags readable';
 exception when insufficient_privilege then null; end;
 begin
  perform public.schools_library_add_title(a,'Disabled',null,null);
  raise exception 'Active owner bypassed the disabled Library RPC';
 exception when insufficient_privilege then null; end;
 perform set_config('request.jwt.claims',jsonb_build_object('sub',op,'aal','aal2')::text,true);
 perform public.schools_set_feature_flags(b,'{"library":false}');
 if not exists(select 1 from public.school_library_titles where school_id=b) then raise exception 'Disabling destroyed data'; end if;
 perform public.schools_set_feature_flags(b,'{"library":true}');
 perform public.schools_set_feature_flags(a,'{"transport":false}');
 perform set_config('request.jwt.claims',jsonb_build_object('sub',member_id,'aal','aal2')::text,true);
 execute 'set local role authenticated';
 if exists(select 1 from public.school_transport_routes where school_id=a) then raise exception 'Disabled module leaked through RLS'; end if;
 execute 'reset role';
 perform set_config('request.jwt.claims',jsonb_build_object('sub',op,'aal','aal2')::text,true);
 if not (public.schools_feature_flags(b)->>'library')::boolean then raise exception 'Re-enable failed'; end if;
end $test$;
rollback;
