begin;
create table public.school_calendar_events(
 school_id uuid not null references public.schools(id), id uuid not null default gen_random_uuid(),
 title text not null check(length(trim(title)) between 1 and 120),
 starts_at timestamptz not null, ends_at timestamptz not null, published boolean not null default false,
 created_by uuid not null default auth.uid(), created_at timestamptz not null default now(),
 primary key(school_id,id), check(ends_at>starts_at and ends_at-starts_at<=interval '60 days')
);
create index school_calendar_events_time on public.school_calendar_events(school_id,starts_at);
create table public.school_student_progression(
 school_id uuid not null, id uuid not null default gen_random_uuid(),
 student_id uuid not null, from_class_id uuid not null, to_class_id uuid,
 decision text not null check(decision in ('promote','retain','graduate','withdraw')),
 effective_day date not null, created_by uuid not null default auth.uid(), created_at timestamptz not null default now(),
 primary key(school_id,id),
 unique(school_id,student_id,from_class_id),
 foreign key(school_id,student_id) references public.school_students(school_id,id),
 foreign key(school_id,from_class_id) references public.school_classes(school_id,id),
 foreign key(school_id,to_class_id) references public.school_classes(school_id,id),
 check((decision='promote' and to_class_id is not null and to_class_id<>from_class_id) or (decision<>'promote' and to_class_id is null))
);
create index school_progression_day on public.school_student_progression(school_id,effective_day);
alter table public.school_calendar_events enable row level security;
alter table public.school_student_progression enable row level security;
revoke all on public.school_calendar_events,public.school_student_progression from public,anon,authenticated;
grant select(school_id,id,title,starts_at,ends_at,published) on public.school_calendar_events to authenticated;
grant select(school_id,id,student_id,from_class_id,to_class_id,decision,effective_day,created_at) on public.school_student_progression to authenticated;
grant insert(school_id,title,starts_at,ends_at,published),update(title,starts_at,ends_at,published) on public.school_calendar_events to authenticated;
grant insert(school_id,student_id,from_class_id,to_class_id,decision,effective_day) on public.school_student_progression to authenticated;
create policy calendar_read on public.school_calendar_events for select to authenticated using (
 (published and schools_private.has_role(school_id)) or schools_private.has_role(school_id,array['owner','principal','vice_principal','administrator']::public.school_role[]));
create policy calendar_add on public.school_calendar_events for insert to authenticated with check (
 schools_private.has_role(school_id,array['owner','principal','vice_principal','administrator']::public.school_role[]));
create policy calendar_update on public.school_calendar_events for update to authenticated using (
 schools_private.has_role(school_id,array['owner','principal','vice_principal','administrator']::public.school_role[]))
 with check (schools_private.has_role(school_id,array['owner','principal','vice_principal','administrator']::public.school_role[]));
create policy progression_read on public.school_student_progression for select to authenticated using (
 schools_private.can_read_student(school_id,student_id));
create policy progression_add on public.school_student_progression for insert to authenticated with check (
 schools_private.has_role(school_id,array['owner','principal','vice_principal','administrator']::public.school_role[])
 and exists(select 1 from public.school_students s where s.school_id=school_student_progression.school_id and s.id=school_student_progression.student_id and s.class_id=school_student_progression.from_class_id));
commit;
