begin;
create table public.school_transport_routes(
 school_id uuid not null references public.schools(id),id uuid not null default gen_random_uuid(),
 name text not null check(length(btrim(name)) between 1 and 100),
 vehicle_label text not null check(length(btrim(vehicle_label)) between 1 and 80),
 capacity integer not null check(capacity between 1 and 200),
 driver_user_id uuid references auth.users(id) on delete set null,
 allocation_revision bigint not null default 0,
 primary key(school_id,id),unique(school_id,name));
create table public.school_transport_stops(
 school_id uuid not null,route_id uuid not null,id uuid not null default gen_random_uuid(),
 name text not null check(length(btrim(name)) between 1 and 100),
 stop_order integer not null check(stop_order between 1 and 500),
 primary key(school_id,route_id,id),unique(school_id,route_id,stop_order),
 foreign key(school_id,route_id) references public.school_transport_routes(school_id,id));
create table public.school_transport_allocations(
 school_id uuid not null,route_id uuid not null,stop_id uuid not null,student_id uuid not null,
 primary key(school_id,student_id),
 foreign key(school_id,route_id,stop_id) references public.school_transport_stops(school_id,route_id,id),
 foreign key(school_id,student_id) references public.school_students(school_id,id));
create index school_transport_alloc_route on public.school_transport_allocations(school_id,route_id,stop_id);
create index school_transport_drivers on public.school_transport_routes(driver_user_id,school_id) where driver_user_id is not null;
create function schools_private.transport_staff(p_school uuid) returns boolean language sql stable security invoker set search_path='' as $$
 select schools_private.has_role(p_school,array['owner','administrator','principal','transport_manager']::public.school_role[])
 $$;
create function schools_private.transport_child(p_school uuid,p_student uuid) returns boolean language sql stable security definer set search_path='' as $$
 select exists(select 1 from public.school_students s where s.school_id=p_school and s.id=p_student and (
 (s.user_id=(select auth.uid()) and schools_private.has_role(p_school,array['student']::public.school_role[]))
 or (schools_private.has_role(p_school,array['parent']::public.school_role[]) and exists(
 select 1 from schools_private.guardians g where g.school_id=p_school and g.student_id=p_student and g.guardian_user_id=(select auth.uid())))))
 $$;
create function schools_private.transport_driver(p_school uuid,p_route uuid) returns boolean language sql stable security definer set search_path='' as $$
 select schools_private.has_role(p_school,array['driver']::public.school_role[]) and exists(
 select 1 from public.school_transport_routes r where r.school_id=p_school and r.id=p_route and r.driver_user_id=(select auth.uid()))
 $$;
create function schools_private.transport_family_route(p_school uuid,p_route uuid,p_stop uuid default null) returns boolean language sql stable security definer set search_path='' as $$
 select exists(select 1 from public.school_transport_allocations a
 where a.school_id=p_school and a.route_id=p_route and (p_stop is null or a.stop_id=p_stop)
 and schools_private.transport_child(p_school,a.student_id))
 $$;
revoke execute on function schools_private.transport_staff(uuid),schools_private.transport_child(uuid,uuid),schools_private.transport_driver(uuid,uuid),schools_private.transport_family_route(uuid,uuid,uuid) from public,anon,authenticated;
grant execute on function schools_private.transport_staff(uuid),schools_private.transport_child(uuid,uuid),schools_private.transport_driver(uuid,uuid),schools_private.transport_family_route(uuid,uuid,uuid) to authenticated;
alter table public.school_transport_routes enable row level security;
alter table public.school_transport_stops enable row level security;
alter table public.school_transport_allocations enable row level security;
revoke all on public.school_transport_routes,public.school_transport_stops,public.school_transport_allocations from public,anon,authenticated;
grant select (id,school_id,name,vehicle_label,capacity,driver_user_id) on public.school_transport_routes to authenticated;
grant select on public.school_transport_stops,public.school_transport_allocations to authenticated;
create policy transport_routes_read on public.school_transport_routes for select to authenticated using (
 schools_private.transport_staff(school_id) or schools_private.transport_driver(school_id,id) or schools_private.transport_family_route(school_id,id));
create policy transport_stops_read on public.school_transport_stops for select to authenticated using (
 schools_private.transport_staff(school_id) or schools_private.transport_driver(school_id,route_id) or schools_private.transport_family_route(school_id,route_id,id));
create policy transport_allocations_read on public.school_transport_allocations for select to authenticated using (
 schools_private.transport_staff(school_id) or schools_private.transport_driver(school_id,route_id) or schools_private.transport_child(school_id,student_id));
create function public.schools_transport_add_route(p_school_id uuid,p_name text,p_vehicle_label text,p_capacity integer,p_driver_user_id uuid) returns uuid language plpgsql security definer set search_path='' as $$
declare result uuid; seats integer;
begin
 if (select auth.uid()) is null or not schools_private.transport_staff(p_school_id) then raise exception 'Transport access denied' using errcode='42501'; end if;
 if p_driver_user_id is not null and not exists(select 1 from public.school_memberships m where m.school_id=p_school_id and m.user_id=p_driver_user_id and m.active and m.role='driver') then raise exception 'Choose an active driver in this school' using errcode='22023'; end if;
 insert into public.school_transport_routes(school_id,name,vehicle_label,capacity,driver_user_id) values(p_school_id,btrim(p_name),btrim(p_vehicle_label),p_capacity,p_driver_user_id) returning id into result;
 return result;
end;
$$;
revoke execute on function public.schools_transport_add_route(uuid,text,text,integer,uuid) from public,anon,authenticated;
grant execute on function public.schools_transport_add_route(uuid,text,text,integer,uuid) to authenticated;
create function public.schools_transport_add_stop(p_school_id uuid,p_route_id uuid,p_name text,p_stop_order integer) returns uuid language plpgsql security definer set search_path='' as $$
declare result uuid; seats integer;
begin
 if (select auth.uid()) is null or not schools_private.transport_staff(p_school_id) then raise exception 'Transport access denied' using errcode='42501'; end if;
 insert into public.school_transport_stops(school_id,route_id,name,stop_order) values(p_school_id,p_route_id,btrim(p_name),p_stop_order) returning id into result;
 return result;
end;
$$;
revoke execute on function public.schools_transport_add_stop(uuid,uuid,text,integer) from public,anon,authenticated;
grant execute on function public.schools_transport_add_stop(uuid,uuid,text,integer) to authenticated;
create function public.schools_transport_assign(p_school_id uuid,p_route_id uuid,p_stop_id uuid,p_student_id uuid) returns uuid language plpgsql security definer set search_path='' as $$
declare result uuid; seats integer;
begin
 if (select auth.uid()) is null or not schools_private.transport_staff(p_school_id) then raise exception 'Transport access denied' using errcode='42501'; end if;
 update public.school_transport_routes set allocation_revision=allocation_revision+1 where school_id=p_school_id and id=p_route_id returning capacity into seats;
 if not found then raise exception 'Route not found' using errcode='22023'; end if;
 if (select count(*) from public.school_transport_allocations where school_id=p_school_id and route_id=p_route_id)>=seats then raise exception 'Route is full' using errcode='22023'; end if;
 insert into public.school_transport_allocations(school_id,route_id,stop_id,student_id) values(p_school_id,p_route_id,p_stop_id,p_student_id) returning student_id into result;
 return result;
end;
$$;
revoke execute on function public.schools_transport_assign(uuid,uuid,uuid,uuid) from public,anon,authenticated;
grant execute on function public.schools_transport_assign(uuid,uuid,uuid,uuid) to authenticated;
create function public.schools_transport_unassign(p_school_id uuid,p_route_id uuid,p_student_id uuid) returns uuid language plpgsql security definer set search_path='' as $$
declare result uuid; seats integer;
begin
 if (select auth.uid()) is null or not schools_private.transport_staff(p_school_id) then raise exception 'Transport access denied' using errcode='42501'; end if;
 update public.school_transport_routes set allocation_revision=allocation_revision+1 where school_id=p_school_id and id=p_route_id;
 if not found then raise exception 'Route not found' using errcode='22023'; end if;
 delete from public.school_transport_allocations where school_id=p_school_id and route_id=p_route_id and student_id=p_student_id returning student_id into result;
 if not found then raise exception 'Allocation not found' using errcode='22023'; end if;
 return result;
end;
$$;
revoke execute on function public.schools_transport_unassign(uuid,uuid,uuid) from public,anon,authenticated;
grant execute on function public.schools_transport_unassign(uuid,uuid,uuid) to authenticated;
commit;
