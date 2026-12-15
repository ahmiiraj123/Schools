begin;
create table schools_private.welfare_enrollment (
 school_id uuid primary key references public.schools(id), enabled boolean not null default false,
 approved_at timestamptz, review_due timestamptz,
 check(not enabled or (approved_at is not null and review_due is not null and review_due>approved_at)));
create table schools_private.welfare_assignments (
 school_id uuid not null, student_id uuid not null, nurse_id uuid not null references auth.users(id) on delete cascade,
 expires_at timestamptz not null, primary key(school_id,student_id,nurse_id),
 foreign key(school_id,student_id) references public.school_students(school_id,id));
alter table schools_private.welfare_enrollment enable row level security;
alter table schools_private.welfare_assignments enable row level security;
revoke all on schools_private.welfare_enrollment,schools_private.welfare_assignments from public,anon,authenticated;
create function schools_private.welfare_scope(p_school uuid,p_student uuid default null) returns boolean
language sql stable security definer set search_path='' as $$
 select auth.uid() is not null
 and schools_private.has_role(p_school,array['nurse']::public.school_role[])
 and exists(select 1 from schools_private.welfare_enrollment e where e.school_id=p_school and e.enabled and e.approved_at<=statement_timestamp() and e.review_due>statement_timestamp())
 and (p_student is null or exists(select 1 from schools_private.welfare_assignments a where a.school_id=p_school and a.student_id=p_student and a.nurse_id=auth.uid() and a.expires_at>statement_timestamp()));
$$;
create function schools_private.welfare_nurse_roster(p_school uuid)
returns table(student_id uuid,display_name text) language sql stable security definer set search_path='' as $$
 select s.id,s.display_name from public.school_students s join schools_private.welfare_assignments a
 on a.school_id=s.school_id and a.student_id=s.id and a.nurse_id=auth.uid() and a.expires_at>statement_timestamp()
 where s.school_id=p_school and schools_private.welfare_scope(p_school) order by s.display_name,s.id limit 200;
$$;
revoke execute on function schools_private.welfare_scope(uuid,uuid),schools_private.welfare_nurse_roster(uuid) from public,anon,authenticated;
grant execute on function schools_private.welfare_scope(uuid,uuid),schools_private.welfare_nurse_roster(uuid) to authenticated;
create function public.schools_welfare_context(p_school uuid) returns jsonb language sql stable security invoker set search_path='' as $$
 select jsonb_build_object('enabled',schools_private.welfare_scope(p_school),'roster',
  coalesce((select jsonb_agg(to_jsonb(r)) from schools_private.welfare_nurse_roster(p_school) r),'[]'::jsonb));
$$;
revoke execute on function public.schools_welfare_context(uuid) from public,anon,authenticated;
grant execute on function public.schools_welfare_context(uuid) to authenticated;
create table public.school_welfare_followups (
 school_id uuid not null, id uuid not null default gen_random_uuid(), student_id uuid not null,
 nurse_id uuid not null default auth.uid() references auth.users(id), follow_up_on date not null,
 created_at timestamptz not null default statement_timestamp(),
 close_request boolean not null default false, closed_at timestamptz, closed_by uuid references auth.users(id),
 primary key(school_id,id),
 foreign key(school_id,student_id) references public.school_students(school_id,id),
 check(close_request=(closed_at is not null)));
create unique index welfare_one_open_per_nurse on public.school_welfare_followups(school_id,student_id,nurse_id) where closed_at is null;
create index welfare_nurse_schedule on public.school_welfare_followups(school_id,nurse_id,follow_up_on);
create function schools_private.welfare_stamp_close() returns trigger language plpgsql set search_path='' as $$
begin
 if new.close_request is not true or old.closed_at is not null or auth.uid() is null then raise exception 'An open follow-up is required' using errcode='23514';end if;
 new.closed_by=auth.uid();new.closed_at=statement_timestamp();return new;
end $$;
revoke execute on function schools_private.welfare_stamp_close() from public,anon,authenticated;
create trigger welfare_stamp_close before update of close_request on public.school_welfare_followups for each row execute function schools_private.welfare_stamp_close();
alter table public.school_welfare_followups enable row level security;
revoke all on public.school_welfare_followups from public,anon,authenticated;
grant select on public.school_welfare_followups to authenticated;
grant insert(school_id,student_id,follow_up_on),update(close_request) on public.school_welfare_followups to authenticated;
create policy welfare_read on public.school_welfare_followups for select to authenticated using (
 nurse_id=(select auth.uid()) and schools_private.welfare_scope(school_id,student_id));
create policy welfare_create on public.school_welfare_followups for insert to authenticated with check (
 nurse_id=(select auth.uid()) and schools_private.welfare_scope(school_id,student_id)
 and follow_up_on between current_date and current_date+90);
create policy welfare_close on public.school_welfare_followups for update to authenticated using (
 closed_at is null and nurse_id=(select auth.uid()) and schools_private.welfare_scope(school_id,student_id))
 with check (closed_by=(select auth.uid()) and nurse_id=(select auth.uid()) and schools_private.welfare_scope(school_id,student_id));
commit;