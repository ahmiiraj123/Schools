begin;
create table public.school_announcements (
 school_id uuid not null references public.schools(id), id uuid not null default gen_random_uuid(),
 title text not null check (char_length(btrim(title)) between 1 and 160),
 body text not null check (char_length(btrim(body)) between 1 and 4000),
 audience public.school_role, published_by uuid default auth.uid() references auth.users(id) on delete set null,
 published_at timestamptz not null default statement_timestamp(), primary key(school_id,id));
create index school_announcements_inbox on public.school_announcements(school_id,published_at desc,id);
create table public.school_announcement_receipts (
 school_id uuid not null, announcement_id uuid not null, user_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
 read_at timestamptz not null default statement_timestamp(), primary key(school_id,announcement_id,user_id),
 foreign key(school_id,announcement_id) references public.school_announcements(school_id,id) on delete cascade);
create index school_announcement_receipts_by_user on public.school_announcement_receipts (school_id,user_id);
create table public.school_branch_preferences (
 school_id uuid not null, branch_id uuid not null,
 public_label text not null check(char_length(btrim(public_label)) between 1 and 120),
 contact_email text check(char_length(contact_email) <=254 and contact_email ~ '^[^[:space:]@]+@[^[:space:]@]+[.][^[:space:]@]+$'),
 primary key(school_id,branch_id),
 foreign key(school_id,branch_id) references public.school_branches(school_id,id) on delete cascade);
alter table public.school_announcements enable row level security;
alter table public.school_announcement_receipts enable row level security;
alter table public.school_branch_preferences enable row level security;
revoke all on public.school_announcements,public.school_announcement_receipts,public.school_branch_preferences from public,anon,authenticated;
grant select on public.school_announcements,public.school_announcement_receipts,public.school_branch_preferences to authenticated;
grant insert(school_id,title,body,audience) on public.school_announcements to authenticated;
grant insert(school_id,announcement_id) on public.school_announcement_receipts to authenticated;
grant insert(school_id,branch_id,public_label,contact_email), update(public_label,contact_email) on public.school_branch_preferences to authenticated;
create policy announcement_read on public.school_announcements for select to authenticated using (
 case when audience is null then schools_private.has_role(school_id)
 else schools_private.has_role(school_id, array[audience,'owner','principal','vice_principal','administrator']::public.school_role[]) end);
create policy announcement_publish on public.school_announcements for insert to authenticated with check (
 published_by=(select auth.uid()) and schools_private.has_role(school_id,array['owner','principal','vice_principal','administrator']::public.school_role[]));
create policy receipt_read on public.school_announcement_receipts for select to authenticated using (
 user_id=(select auth.uid()) and schools_private.has_role(school_id));
create policy receipt_mark on public.school_announcement_receipts for insert to authenticated with check (
 user_id=(select auth.uid()) and exists (
 select 1 from public.school_announcements a where a.school_id=school_announcement_receipts.school_id and a.id=school_announcement_receipts.announcement_id));
create policy branch_preferences_read on public.school_branch_preferences for select to authenticated using (schools_private.has_role(school_id));
create policy branch_preferences_insert on public.school_branch_preferences for insert to authenticated with check (
 schools_private.has_role(school_id,array['owner','administrator']::public.school_role[]));
create policy branch_preferences_edit on public.school_branch_preferences for update to authenticated using (
 schools_private.has_role(school_id,array['owner','administrator']::public.school_role[])) with check (
 schools_private.has_role(school_id,array['owner','administrator']::public.school_role[]));
commit;