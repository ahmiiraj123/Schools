begin;
create table public.school_hostel_rooms(
 school_id uuid not null,id uuid not null default gen_random_uuid(),branch_id uuid not null,
 room_label text not null check(char_length(btrim(room_label)) between 1 and 60),
 primary key(school_id,id),unique(school_id,branch_id,room_label),
 foreign key(school_id,branch_id) references public.school_branches(school_id,id));
create table public.school_hostel_beds(
 school_id uuid not null,id uuid not null default gen_random_uuid(),room_id uuid not null,
 bed_label text not null check(char_length(btrim(bed_label)) between 1 and 40),
 primary key(school_id,id),unique(school_id,room_id,bed_label),
 foreign key(school_id,room_id) references public.school_hostel_rooms(school_id,id));
create table public.school_hostel_occupancy(
 school_id uuid not null,id uuid not null default gen_random_uuid(),bed_id uuid not null,student_id uuid not null,
 arrived_at timestamptz not null default clock_timestamp(),assigned_by uuid default auth.uid() references auth.users(id) on delete set null,
 release_bed boolean not null default false,left_at timestamptz,released_by uuid references auth.users(id) on delete set null,
 primary key(school_id,id),
 foreign key(school_id,bed_id) references public.school_hostel_beds(school_id,id),
 foreign key(school_id,student_id) references public.school_students(school_id,id),
 check(release_bed=(left_at is not null)),check(left_at is null or left_at>=arrived_at));
create unique index hostel_one_active_student_per_bed on public.school_hostel_occupancy(school_id,bed_id) where left_at is null;
create unique index hostel_one_active_bed_per_student on public.school_hostel_occupancy(school_id,student_id) where left_at is null;
create index hostel_student_history on public.school_hostel_occupancy(school_id,student_id,arrived_at desc);
-- Stamp AFTER acquiring the bed lock. A concurrent allocation must timestamp after a release.
create function schools_private.hostel_stamp_arrival() returns trigger language plpgsql security definer set search_path='' as $$
begin
 if auth.uid() is null or not schools_private.has_role(new.school_id,array['owner','administrator']::public.school_role[]) then
  raise exception 'Hostel access denied' using errcode='42501';end if;
 perform 1 from public.school_hostel_beds b where b.school_id=new.school_id and b.id=new.bed_id for update;
 if not found then raise exception 'Unknown bed' using errcode='23503';end if;
 new.arrived_at=clock_timestamp(); return new;
end $$;
create function schools_private.hostel_stamp_release() returns trigger language plpgsql set search_path='' as $$
begin
 if new.release_bed is not true or old.left_at is not null or auth.uid() is null then raise exception 'Open allocation required' using errcode='23514';end if;
 new.left_at=clock_timestamp();new.released_by=auth.uid();return new;
end $$;
revoke execute on function schools_private.hostel_stamp_arrival(),schools_private.hostel_stamp_release() from public,anon,authenticated;
create trigger hostel_stamp_arrival before insert on public.school_hostel_occupancy for each row execute function schools_private.hostel_stamp_arrival();
create trigger hostel_stamp_release before update of release_bed on public.school_hostel_occupancy for each row execute function schools_private.hostel_stamp_release();
create table public.school_canteen_items(
 school_id uuid not null,id uuid not null default gen_random_uuid(),branch_id uuid not null,
 label text not null check(char_length(btrim(label)) between 1 and 100),
 meal text not null check(meal in ('breakfast','lunch','snack','dinner')),
 serving_date date not null, price_minor integer not null check(price_minor between 0 and 1000000),
 currency text not null check(currency in ('GBP','USD','EUR','PKR')), active boolean not null default true,
 created_by uuid default auth.uid() references auth.users(id) on delete set null, created_at timestamptz not null default statement_timestamp(),
 edited_by uuid references auth.users(id) on delete set null, edited_at timestamptz,
 primary key(school_id,id), foreign key(school_id,branch_id) references public.school_branches(school_id,id),
 unique(school_id,branch_id,serving_date,meal,label));
create index canteen_by_date on public.school_canteen_items(school_id,branch_id,serving_date);
create function schools_private.stamp_menu_edit() returns trigger language plpgsql set search_path='' as $$
begin new.edited_by=auth.uid();new.edited_at=statement_timestamp();return new;end $$;
revoke execute on function schools_private.stamp_menu_edit() from public,anon,authenticated;
create trigger stamp_menu_edit before update on public.school_canteen_items for each row execute function schools_private.stamp_menu_edit();
alter table public.school_hostel_rooms enable row level security;
alter table public.school_hostel_beds enable row level security;
alter table public.school_hostel_occupancy enable row level security;
alter table public.school_canteen_items enable row level security;
revoke all on public.school_hostel_rooms,public.school_hostel_beds,public.school_hostel_occupancy,public.school_canteen_items from public,anon,authenticated;
grant select on public.school_hostel_rooms,public.school_hostel_beds,public.school_hostel_occupancy,public.school_canteen_items to authenticated;
grant insert(school_id,branch_id,room_label) on public.school_hostel_rooms to authenticated;
grant insert(school_id,room_id,bed_label) on public.school_hostel_beds to authenticated;
grant insert(school_id,bed_id,student_id),update(release_bed) on public.school_hostel_occupancy to authenticated;
grant insert(school_id,branch_id,label,meal,serving_date,price_minor,currency),update(label,meal,serving_date,price_minor,currency,active) on public.school_canteen_items to authenticated;
create policy hostel_room_read on public.school_hostel_rooms for select to authenticated using (
 schools_private.has_role(school_id,array['owner','administrator']::public.school_role[]));
create policy hostel_room_add on public.school_hostel_rooms for insert to authenticated with check (
 schools_private.has_role(school_id,array['owner','administrator']::public.school_role[]));
create policy hostel_bed_read on public.school_hostel_beds for select to authenticated using (
 schools_private.has_role(school_id,array['owner','administrator']::public.school_role[]));
create policy hostel_bed_add on public.school_hostel_beds for insert to authenticated with check (
 schools_private.has_role(school_id,array['owner','administrator']::public.school_role[]));
create policy hostel_occupancy_read on public.school_hostel_occupancy for select to authenticated using (
 schools_private.has_role(school_id,array['owner','administrator']::public.school_role[]));
create policy hostel_occupancy_add on public.school_hostel_occupancy for insert to authenticated with check (
 assigned_by=(select auth.uid()) and schools_private.has_role(school_id,array['owner','administrator']::public.school_role[]));
create policy hostel_occupancy_release on public.school_hostel_occupancy for update to authenticated using (
 left_at is null and schools_private.has_role(school_id,array['owner','administrator']::public.school_role[]))
 with check (released_by=(select auth.uid()) and schools_private.has_role(school_id,array['owner','administrator']::public.school_role[]));
create policy canteen_read on public.school_canteen_items for select to authenticated using (
 schools_private.has_role(school_id,array['owner','administrator']::public.school_role[]) or (active and schools_private.has_role(school_id)));
create policy canteen_add on public.school_canteen_items for insert to authenticated with check (
 created_by=(select auth.uid()) and schools_private.has_role(school_id,array['owner','administrator']::public.school_role[]));
create policy canteen_edit on public.school_canteen_items for update to authenticated using (
 schools_private.has_role(school_id,array['owner','administrator']::public.school_role[]))
 with check (edited_by=(select auth.uid()) and schools_private.has_role(school_id,array['owner','administrator']::public.school_role[]));
commit;