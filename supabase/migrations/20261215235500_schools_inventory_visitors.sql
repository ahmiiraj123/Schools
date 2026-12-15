begin;
create table public.school_inventory_items (
 school_id uuid not null, id uuid not null default gen_random_uuid(), branch_id uuid not null, sku text not null check(sku~'^[A-Z0-9][A-Z0-9_-]{0,39}$'),
 label text not null check(char_length(btrim(label)) between 1 and 120), quantity integer not null default 0 check(quantity between 0 and 100000000),
 created_at timestamptz not null default statement_timestamp(), created_by uuid default auth.uid() references auth.users(id) on delete set null,
 primary key(school_id,id),unique(school_id,branch_id,sku),foreign key(school_id,branch_id) references public.school_branches(school_id,id));
create table public.school_inventory_movements (
 school_id uuid not null, id uuid not null, item_id uuid not null, delta integer not null check(delta between -100000 and 100000 and delta<>0),
 reason text not null check(reason in ('delivery','issued','returned','adjustment')),
 recorded_by uuid default auth.uid() references auth.users(id) on delete set null, recorded_at timestamptz not null default statement_timestamp(),
 primary key(school_id,id),foreign key(school_id,item_id) references public.school_inventory_items(school_id,id));
create index inventory_movements_by_item on public.school_inventory_movements(school_id,item_id,recorded_at desc);
create function schools_private.apply_inventory_movement() returns trigger language plpgsql security definer set search_path='' as $$
begin
 if not schools_private.has_role(new.school_id,array['owner','administrator','support_staff']::public.school_role[]) or
 new.recorded_by is distinct from auth.uid() or auth.uid() is null then raise exception 'Inventory access denied' using errcode='42501';end if;
 update public.school_inventory_items set quantity=quantity+new.delta
 where school_id=new.school_id and id=new.item_id and quantity+new.delta between 0 and 100000000;
 if not found then raise exception 'Stock adjustment would exceed bounds, or item is missing' using errcode='23514';end if;
 return new;
end $$;
revoke execute on function schools_private.apply_inventory_movement() from public,anon,authenticated;
create trigger apply_inventory_movement after insert on public.school_inventory_movements for each row execute function schools_private.apply_inventory_movement();
create table public.school_visits (
 school_id uuid not null, id uuid not null default gen_random_uuid(), branch_id uuid not null,
 visitor_label text not null check(char_length(btrim(visitor_label)) between 1 and 80),
 purpose text not null check(purpose in ('meeting','pickup','delivery','contractor','other')),
 checked_in_by uuid default auth.uid() references auth.users(id) on delete set null, checked_in_at timestamptz not null default statement_timestamp(),
 checked_out_at timestamptz, checked_out_by uuid references auth.users(id) on delete set null,
 mark_checkout boolean not null default false, primary key(school_id,id),
 foreign key(school_id,branch_id) references public.school_branches(school_id,id),
 check(mark_checkout=(checked_out_at is not null)));
create index school_visits_recent on public.school_visits(school_id,branch_id,checked_in_at desc);
create function schools_private.stamp_school_checkout() returns trigger language plpgsql set search_path='' as $$
begin
 if new.mark_checkout is not true or old.checked_out_at is not null or auth.uid() is null then
  raise exception 'An open visit is required for checkout' using errcode='23514';end if;
 new.checked_out_at=statement_timestamp();new.checked_out_by=auth.uid();return new;
end $$;
revoke execute on function schools_private.stamp_school_checkout() from public,anon,authenticated;
create trigger stamp_school_checkout before update of mark_checkout on public.school_visits for each row execute function schools_private.stamp_school_checkout();
alter table public.school_inventory_items enable row level security;
alter table public.school_inventory_movements enable row level security;
alter table public.school_visits enable row level security;
revoke all on public.school_inventory_items,public.school_inventory_movements,public.school_visits from public,anon,authenticated;
grant select on public.school_inventory_items,public.school_inventory_movements,public.school_visits to authenticated;
grant insert(school_id,branch_id,sku,label) on public.school_inventory_items to authenticated;
grant insert(school_id,id,item_id,delta,reason) on public.school_inventory_movements to authenticated;
grant insert(school_id,branch_id,visitor_label,purpose),update(mark_checkout) on public.school_visits to authenticated;
create policy inventory_item_read on public.school_inventory_items for select to authenticated using (
 schools_private.has_role(school_id,array['owner','administrator','support_staff']::public.school_role[]));
create policy inventory_item_add on public.school_inventory_items for insert to authenticated with check (
 created_by=(select auth.uid()) and schools_private.has_role(school_id,array['owner','administrator','support_staff']::public.school_role[]));
create policy inventory_movement_read on public.school_inventory_movements for select to authenticated using (
 schools_private.has_role(school_id,array['owner','administrator','support_staff']::public.school_role[]));
create policy inventory_movement_add on public.school_inventory_movements for insert to authenticated with check (
 recorded_by=(select auth.uid()) and schools_private.has_role(school_id,array['owner','administrator','support_staff']::public.school_role[]));
create policy visit_read on public.school_visits for select to authenticated using (
 schools_private.has_role(school_id,array['owner','administrator','receptionist']::public.school_role[]));
create policy visit_add on public.school_visits for insert to authenticated with check (
 checked_in_by=(select auth.uid()) and schools_private.has_role(school_id,array['owner','administrator','receptionist']::public.school_role[]));
create policy visit_close on public.school_visits for update to authenticated using (
 checked_out_at is null and schools_private.has_role(school_id,array['owner','administrator','receptionist']::public.school_role[]))
 with check (checked_out_by=(select auth.uid()) and schools_private.has_role(school_id,array['owner','administrator','receptionist']::public.school_role[]));
commit;