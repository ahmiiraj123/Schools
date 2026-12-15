begin;
create table public.school_payroll_runs(
 school_id uuid not null references public.schools(id),id uuid not null default gen_random_uuid(),
 starts_on date not null,ends_on date not null,
 currency text not null check(currency ~ '^[A-Z]{3}$'),
 status text not null default 'draft' check(status in ('draft','approved')),
 created_at timestamptz not null default now(),approved_at timestamptz,
 primary key(school_id,id),unique(school_id,starts_on,ends_on),
 check(isfinite(starts_on) and isfinite(ends_on) and ends_on>=starts_on and ends_on-starts_on<=366),
 check((status='approved')=(approved_at is not null)));
create table public.school_payroll_lines(
 school_id uuid not null,run_id uuid not null,employee_id uuid not null,
 employee_name text not null check(char_length(trim(employee_name)) between 1 and 120),
 gross_minor bigint not null check(gross_minor between 0 and 1000000000000),
 deductions_minor bigint not null check(deductions_minor>=0 and deductions_minor<=gross_minor),
 net_minor bigint generated always as (gross_minor-deductions_minor) stored,
 updated_at timestamptz not null default now(),
 primary key(school_id,run_id,employee_id),
 foreign key(school_id,run_id) references public.school_payroll_runs(school_id,id));
create index payroll_lines_employee_idx on public.school_payroll_lines(school_id,employee_id,run_id);
alter table public.school_payroll_runs enable row level security;
alter table public.school_payroll_lines enable row level security;
revoke all on public.school_payroll_runs,public.school_payroll_lines from public,anon,authenticated;
grant select on public.school_payroll_runs,public.school_payroll_lines to authenticated;
create function schools_private.payroll_manager(t uuid) returns boolean language sql stable set search_path='' as $$
 select schools_private.has_role(t,array['owner','administrator','accountant','hr_manager']::public.school_role[]);
$$;
create function schools_private.payroll_self(t uuid,r uuid) returns boolean language sql stable security definer set search_path='' as $$
 select schools_private.has_role(t,array['owner','principal','vice_principal','administrator','receptionist','accountant','hr_manager','teacher','librarian','transport_manager','driver','exam_officer','support_staff','nurse']::public.school_role[])
 and exists(select 1 from public.school_payroll_runs a join public.school_payroll_lines l on l.school_id=a.school_id and l.run_id=a.id
 where a.school_id=t and a.id=r and a.status='approved' and l.employee_id=(select auth.uid()));
$$;
revoke all on function schools_private.payroll_manager(uuid),schools_private.payroll_self(uuid,uuid) from public,anon,authenticated;
grant execute on function schools_private.payroll_manager(uuid),schools_private.payroll_self(uuid,uuid) to authenticated;
create policy payroll_runs_read on public.school_payroll_runs for select to authenticated using
 (schools_private.payroll_manager(school_id) or schools_private.payroll_self(school_id,id));
create policy payroll_lines_read on public.school_payroll_lines for select to authenticated using
 (schools_private.payroll_manager(school_id) or (employee_id=(select auth.uid()) and schools_private.payroll_self(school_id,run_id)));
create function public.schools_open_payroll(p_school_id uuid,p_starts_on date,p_ends_on date,p_currency text)
returns uuid language plpgsql security definer set search_path='' as $$
declare v_id uuid;v_currency text;
begin
 if not schools_private.payroll_manager(p_school_id) then raise exception 'Payroll access denied' using errcode='42501'; end if;
 if p_starts_on is null or p_ends_on is null or not isfinite(p_starts_on) or not isfinite(p_ends_on) or p_ends_on<p_starts_on or p_ends_on-p_starts_on>366
 then raise exception 'Invalid period' using errcode='22023'; end if;
 perform 1 from public.schools where id=p_school_id and status='active' for update;
 if not found then raise exception 'School not active' using errcode='42501'; end if;
 select id,currency into v_id,v_currency from public.school_payroll_runs where school_id=p_school_id and starts_on=p_starts_on and ends_on=p_ends_on;
 if found then
  if v_currency is distinct from p_currency then raise exception 'Period already has another currency' using errcode='22023'; end if;
  return v_id;
 end if;
 if exists(select 1 from public.school_payroll_runs r where r.school_id=p_school_id and r.starts_on<=p_ends_on and r.ends_on>=p_starts_on)
 then raise exception 'Payroll periods cannot overlap' using errcode='22023'; end if;
 insert into public.school_payroll_runs(school_id,starts_on,ends_on,currency) values(p_school_id,p_starts_on,p_ends_on,p_currency) returning id into v_id;
 perform schools_private.log_write(p_school_id,'payroll.run_created',v_id);
 return v_id;
end $$;
create function public.schools_save_payroll_line(p_school_id uuid,p_run_id uuid,p_employee_id uuid,p_gross_minor bigint,p_deductions_minor bigint)
returns void language plpgsql security definer set search_path='' as $$
declare v_name text;
begin
 if not schools_private.payroll_manager(p_school_id) then raise exception 'Payroll access denied' using errcode='42501'; end if;
 perform 1 from public.school_payroll_runs where school_id=p_school_id and id=p_run_id and status='draft' for update;
 if not found then raise exception 'Draft payroll run not found' using errcode='22023'; end if;
 select d.display_name into v_name from public.school_staff_directory d join public.school_memberships m
   on m.school_id=d.school_id and m.user_id=d.user_id and m.role=d.staff_role
 where d.school_id=p_school_id and d.user_id=p_employee_id and m.active;
 if not found then raise exception 'Active employee not found' using errcode='22023'; end if;
 insert into public.school_payroll_lines as line(school_id,run_id,employee_id,employee_name,gross_minor,deductions_minor)
 values(p_school_id,p_run_id,p_employee_id,v_name,p_gross_minor,p_deductions_minor)
 on conflict(school_id,run_id,employee_id) do update set employee_name=excluded.employee_name,gross_minor=excluded.gross_minor,
   deductions_minor=excluded.deductions_minor,updated_at=now()
 where (line.employee_name,line.gross_minor,line.deductions_minor) is distinct from (excluded.employee_name,excluded.gross_minor,excluded.deductions_minor);
 if found then perform schools_private.log_write(p_school_id,'payroll.line_saved',p_run_id); end if;
end $$;
create function public.schools_approve_payroll(p_school_id uuid,p_run_id uuid)
returns void language plpgsql security definer set search_path='' as $$
declare v_status text;
begin
 if not schools_private.has_role(p_school_id,array['owner','administrator','accountant']::public.school_role[]) then
 raise exception 'Payroll approval access denied' using errcode='42501'; end if;
 select status into v_status from public.school_payroll_runs where school_id=p_school_id and id=p_run_id for update;
 if not found then raise exception 'Payroll run not found' using errcode='22023'; end if;
 if v_status='approved' then return; end if;
 if not exists(select 1 from public.school_payroll_lines where school_id=p_school_id and run_id=p_run_id) then
 raise exception 'Add at least one payroll line' using errcode='22023'; end if;
 update public.school_payroll_runs set status='approved',approved_at=now() where school_id=p_school_id and id=p_run_id;
 perform schools_private.log_write(p_school_id,'payroll.approved',p_run_id);
end $$;
create function public.schools_payroll_staff_options(p_school_id uuid,p_query text default '')
returns table(user_id uuid,display_name text) language plpgsql stable security definer set search_path='' as $$
begin
 if not schools_private.payroll_manager(p_school_id) then raise exception 'Payroll access denied' using errcode='42501'; end if;
 return query select d.user_id,d.display_name from public.school_staff_directory d join public.school_memberships m
 on m.school_id=d.school_id and m.user_id=d.user_id and m.role=d.staff_role
 where d.school_id=p_school_id and m.active and strpos(lower(d.display_name),lower(left(coalesce(p_query,''),120)))>0
 order by d.display_name,d.user_id limit 100;
end $$;
revoke all on function public.schools_open_payroll(uuid,date,date,text),public.schools_save_payroll_line(uuid,uuid,uuid,bigint,bigint),
 public.schools_approve_payroll(uuid,uuid),public.schools_payroll_staff_options(uuid,text) from public,anon,authenticated;
grant execute on function public.schools_open_payroll(uuid,date,date,text),public.schools_save_payroll_line(uuid,uuid,uuid,bigint,bigint),
 public.schools_approve_payroll(uuid,uuid),public.schools_payroll_staff_options(uuid,text) to authenticated;
commit;
