begin;
create table public.school_library_titles(
 school_id uuid not null references public.schools(id), id uuid not null default gen_random_uuid(),
 title text not null check(length(btrim(title)) between 1 and 200),
 author text check(length(author)<=160), isbn text check(length(isbn)<=24),
 archived boolean not null default false, primary key(school_id,id));
create table public.school_library_copies(
 school_id uuid not null, id uuid not null default gen_random_uuid(), title_id uuid not null,
 barcode text not null check(length(btrim(barcode)) between 1 and 80),
 status text not null default 'available' check(status in ('available','checked_out')),
 primary key(school_id,id), unique(school_id,barcode),
 foreign key(school_id,title_id) references public.school_library_titles(school_id,id));
create index school_library_copy_title on public.school_library_copies(school_id,title_id,status);
create table public.school_library_loans(
 school_id uuid not null, id uuid not null default gen_random_uuid(), copy_id uuid not null, student_id uuid not null,
 checked_out_at timestamptz not null default now(), due_on date not null, returned_at timestamptz,
 primary key(school_id,id),
 foreign key(school_id,copy_id) references public.school_library_copies(school_id,id),
 foreign key(school_id,student_id) references public.school_students(school_id,id));
create unique index school_library_one_open_loan on public.school_library_loans(school_id,copy_id) where returned_at is null;
create index school_library_loans_student on public.school_library_loans(school_id,student_id,checked_out_at desc);
alter table public.school_library_titles enable row level security;
alter table public.school_library_copies enable row level security;
alter table public.school_library_loans enable row level security;
revoke all on public.school_library_titles,public.school_library_copies,public.school_library_loans from public,anon,authenticated;
grant select on public.school_library_titles,public.school_library_copies,public.school_library_loans to authenticated;
create function schools_private.library_staff(p_school_id uuid) returns boolean
 language sql stable security invoker set search_path='' as $$
 select schools_private.has_role(p_school_id,array['owner','administrator','principal','librarian']::public.school_role[])
 $$;
revoke execute on function schools_private.library_staff(uuid) from public,anon,authenticated;
grant execute on function schools_private.library_staff(uuid) to authenticated;
create policy library_titles_read on public.school_library_titles for select to authenticated
using (schools_private.has_role(school_id) and (not archived or schools_private.library_staff(school_id)));
create policy library_copies_read on public.school_library_copies for select to authenticated using (
 (select exists (select 1 from public.school_library_titles t where t.school_id=school_library_copies.school_id and t.id=school_library_copies.title_id)));
create function schools_private.library_is_borrower(p_tenant uuid,p_student uuid) returns boolean
 language sql stable security definer set search_path='' as $$
 select exists (select 1 from public.school_students s where s.school_id=p_tenant and s.id=p_student and
 ((s.user_id=(select auth.uid()) and schools_private.has_role(p_tenant,array['student']::public.school_role[])) or
 (schools_private.has_role(p_tenant,array['parent']::public.school_role[]) and
 exists(select 1 from schools_private.guardians g where g.school_id=p_tenant and g.student_id=p_student and g.guardian_user_id=(select auth.uid())))))
 $$;
revoke execute on function schools_private.library_is_borrower(uuid,uuid) from public,anon,authenticated;
grant execute on function schools_private.library_is_borrower(uuid,uuid) to authenticated;
create policy library_loans_read on public.school_library_loans for select to authenticated using (
 schools_private.library_staff(school_id) or schools_private.library_is_borrower(school_id,student_id));
create function public.schools_library_add_title(p_school_id uuid,p_title text,p_author text,p_isbn text) returns uuid language plpgsql security definer set search_path='' as $$
declare result uuid;
begin
 if (select auth.uid()) is null or not schools_private.library_staff(p_school_id) then raise exception 'Library access denied' using errcode='42501'; end if;
 insert into public.school_library_titles(school_id,title,author,isbn) values(p_school_id,btrim(p_title),nullif(btrim(p_author),''),nullif(btrim(p_isbn),'')) returning id into result;
 return result;
end;
$$;
revoke execute on function public.schools_library_add_title(uuid,text,text,text) from public,anon,authenticated;
grant execute on function public.schools_library_add_title(uuid,text,text,text) to authenticated;
create function public.schools_library_add_copy(p_school_id uuid,p_title_id uuid,p_barcode text) returns uuid language plpgsql security definer set search_path='' as $$
declare result uuid;
begin
 if (select auth.uid()) is null or not schools_private.library_staff(p_school_id) then raise exception 'Library access denied' using errcode='42501'; end if;
 if not exists(select 1 from public.school_library_titles where school_id=p_school_id and id=p_title_id and not archived) then raise exception 'Title unavailable' using errcode='22023'; end if;
insert into public.school_library_copies(school_id,title_id,barcode) values(p_school_id,p_title_id,btrim(p_barcode)) returning id into result;
 return result;
end;
$$;
revoke execute on function public.schools_library_add_copy(uuid,uuid,text) from public,anon,authenticated;
grant execute on function public.schools_library_add_copy(uuid,uuid,text) to authenticated;
create function public.schools_library_checkout(p_school_id uuid,p_copy_id uuid,p_student_id uuid,p_due_on date) returns uuid language plpgsql security definer set search_path='' as $$
declare result uuid;
begin
 if (select auth.uid()) is null or not schools_private.library_staff(p_school_id) then raise exception 'Library access denied' using errcode='42501'; end if;
 if p_due_on is null or p_due_on < current_date then raise exception 'Choose a current or future due date' using errcode='22023'; end if;
update public.school_library_copies c set status='checked_out' where c.school_id=p_school_id and c.id=p_copy_id and c.status='available'
and exists(select 1 from public.school_library_titles t where t.school_id=c.school_id and t.id=c.title_id and not t.archived);
if not found then raise exception 'Copy unavailable' using errcode='22023'; end if;
insert into public.school_library_loans(school_id,copy_id,student_id,due_on) values(p_school_id,p_copy_id,p_student_id,p_due_on) returning id into result;
 return result;
end;
$$;
revoke execute on function public.schools_library_checkout(uuid,uuid,uuid,date) from public,anon,authenticated;
grant execute on function public.schools_library_checkout(uuid,uuid,uuid,date) to authenticated;
create function public.schools_library_return(p_school_id uuid,p_loan_id uuid) returns uuid language plpgsql security definer set search_path='' as $$
declare result uuid;
begin
 if (select auth.uid()) is null or not schools_private.library_staff(p_school_id) then raise exception 'Library access denied' using errcode='42501'; end if;
 update public.school_library_loans l set returned_at=now() where l.school_id=p_school_id and l.id=p_loan_id and l.returned_at is null returning copy_id into result;
if not found then raise exception 'Open loan not found' using errcode='22023'; end if;
update public.school_library_copies set status='available' where school_id=p_school_id and id=result and status='checked_out';
if not found then raise exception 'Copy not checked out' using errcode='22023'; end if;
result := p_loan_id;
 return result;
end;
$$;
revoke execute on function public.schools_library_return(uuid,uuid) from public,anon,authenticated;
grant execute on function public.schools_library_return(uuid,uuid) to authenticated;
commit;
