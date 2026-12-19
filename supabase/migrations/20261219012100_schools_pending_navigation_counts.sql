begin;
-- Count actionable work in existing queues. Private storage holds only the rollout
-- baseline and read receipts for explicitly opened, own credited payroll bills.
create table schools_private.payroll_credit_counter_config (
 singleton boolean primary key default true check(singleton),
 initialized_at timestamptz not null default clock_timestamp()
);
insert into schools_private.payroll_credit_counter_config default values;
create table schools_private.payroll_credit_counter_receipts (
 school_id uuid not null, employee_id uuid not null, month_start date not null,
 acknowledged_at timestamptz not null default clock_timestamp(),
 primary key (school_id,employee_id,month_start),
 foreign key (school_id,employee_id,month_start)
  references schools_private.monthly_salary_bills(school_id,employee_id,month_start) on delete cascade
);
alter table schools_private.payroll_credit_counter_config enable row level security;
alter table schools_private.payroll_credit_counter_receipts enable row level security;
revoke all on schools_private.payroll_credit_counter_config,schools_private.payroll_credit_counter_receipts
 from public,anon,authenticated,service_role;

create index schools_counter_admissions_queue on public.school_admissions(school_id,branch_id,stage)
 where stage in ('enquiry','applied','interview','approved');
create index schools_counter_online_admissions_queue on schools_private.public_admissions(school_id)
 where reviewed_at is null;
create index schools_counter_recruitment_queue on schools_private.recruitment_applications(school_id)
 where status in ('received','reviewing','interview');
create index schools_counter_student_leave_queue on schools_private.student_leave(school_id,student_id)
 where status='pending';
create index schools_counter_family_meetings_queue on public.school_family_appointments(school_id,starts_at)
 where status='requested';
create index schools_counter_support_queue on public.school_support_tickets(school_id)
 where status='open';

create function public.schools_pending_navigation_counts(p_school_id uuid,p_branch_id uuid default null)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare
 actor uuid:=auth.uid();
 admin boolean; admission_lead boolean; may_admit boolean; hr boolean; teacher boolean; teacher_leave boolean;
 guardian boolean; student boolean; family_staff boolean; is_employee boolean; self_leave boolean;
 n bigint; a bigint; result jsonb:='{}';
begin
 if actor is null or not coalesce(schools_private.has_role(p_school_id),false) then
  raise exception 'Active school membership required' using errcode='42501';
 end if;
 if p_branch_id is not null and not exists(select from public.school_branches b where b.school_id=p_school_id and b.id=p_branch_id) then
  raise exception 'Branch is not available in this school' using errcode='22023';
 end if;
 admin:=schools_private.has_role(p_school_id,array['owner','administrator']::public.school_role[]);
 admission_lead:=schools_private.has_role(p_school_id,array['owner','administrator','principal','vice_principal']::public.school_role[]);
 may_admit:=admission_lead or schools_private.has_role(p_school_id,array['receptionist']::public.school_role[]);
 hr:=schools_private.has_role(p_school_id,array['owner','administrator','hr_manager']::public.school_role[]);
 teacher:=schools_private.has_role(p_school_id,array['teacher']::public.school_role[]);
 teacher_leave:=teacher and coalesce(schools_private.teacher_action_allowed(p_school_id,'student_leave_decide'),false);
 guardian:=schools_private.has_role(p_school_id,array['parent']::public.school_role[]);
 student:=schools_private.has_role(p_school_id,array['student']::public.school_role[]);
 family_staff:=schools_private.has_role(p_school_id,array['owner','administrator','principal']::public.school_role[]);
 is_employee:=exists(select from public.school_memberships m where m.school_id=p_school_id and m.user_id=actor
  and m.active and m.role not in ('student','parent'));
 self_leave:=is_employee and coalesce(schools_private.staff_leave_panel_allowed(p_school_id),false);

 if may_admit then
  select count(*) into n from public.school_admissions x where x.school_id=p_school_id
   and (p_branch_id is null or x.branch_id=p_branch_id)
   and x.stage in ('enquiry','applied','interview','approved') and (admission_lead or x.stage<>'approved');
  result:=result||jsonb_build_object('admissions',n);
 end if;
 if admin then
  select count(*) into n from schools_private.public_admissions x where x.school_id=p_school_id and x.reviewed_at is null;
  result:=result||jsonb_build_object('online_admissions',n);
  select count(*) into n from schools_private.recruitment_applications x where x.school_id=p_school_id and x.status in ('received','reviewing','interview');
  result:=result||jsonb_build_object('recruitment',n);
  select count(*) into n from schools_private.student_profile_change_requests x
   join public.school_students s on s.school_id=x.school_id and s.id=x.student_id
   where x.school_id=p_school_id and x.status='pending' and
   (p_branch_id is null or exists(select from public.school_classes c where c.school_id=s.school_id and c.id=s.class_id and c.branch_id=p_branch_id));
  select count(*) into a from schools_private.student_access_requests x
   join public.school_students s on s.school_id=x.school_id and s.id=x.student_id and s.user_id=x.requester_id
   join public.school_classes c on c.school_id=s.school_id and c.id=s.class_id
   where x.school_id=p_school_id and x.status='pending' and (p_branch_id is null or c.branch_id=p_branch_id)
   and exists(select from public.school_memberships m where m.school_id=x.school_id and m.user_id=x.requester_id and m.role='student' and not m.active);
  result:=result||jsonb_build_object('students',n+a);
 end if;
 if admin or teacher_leave or student or guardian then
  select count(*) into n from schools_private.student_leave x
   join public.school_students s on s.school_id=x.school_id and s.id=x.student_id
   left join public.school_classes c on c.school_id=s.school_id and c.id=s.class_id
   where x.school_id=p_school_id and x.status='pending' and (
    (c.id is not null and (p_branch_id is null or c.branch_id=p_branch_id) and (admin or (student and s.user_id=actor)
     or (teacher_leave and exists(select from public.school_teacher_subjects t where t.school_id=x.school_id and t.class_id=c.id and t.teacher_user_id=actor))))
    or (guardian and exists(select from schools_private.guardians g where g.school_id=x.school_id and g.student_id=x.student_id
      and g.guardian_user_id=actor and g.verified_at<=statement_timestamp()))
   );
  result:=result||jsonb_build_object('student_leave',n);
 end if;
 if hr or self_leave then
  select count(*) into n from public.school_leave_requests x where x.school_id=p_school_id and (hr or x.employee_id=actor)
   and not exists(select from public.school_leave_decisions d where d.school_id=x.school_id and d.request_id=x.id);
  result:=result||jsonb_build_object('staff_leave',n);
 end if;
 if family_staff or teacher or guardian then
  select count(*) into n from public.school_family_appointments x
   where x.school_id=p_school_id and x.status='requested' and x.starts_at>statement_timestamp()
   and (family_staff or (teacher and x.teacher_user_id=actor and schools_private.family_teacher(x.school_id,x.student_id,actor))
    or (guardian and x.guardian_user_id=actor and exists(select from schools_private.guardians g where g.school_id=x.school_id
     and g.student_id=x.student_id and g.guardian_user_id=actor and g.verified_at<=statement_timestamp())));
  if family_staff then
   select count(*) into a from public.school_support_tickets x where x.school_id=p_school_id and x.status='open';
   n:=n+a;
  end if;
  result:=result||jsonb_build_object('family_services',n);
 end if;
 if is_employee then
  select count(*) into n from schools_private.monthly_salary_bills b
   cross join schools_private.payroll_credit_counter_config cfg
   where b.school_id=p_school_id and b.employee_id=actor and b.credited_at>=cfg.initialized_at
   and b.credited_at<=statement_timestamp()
   and not exists(select from schools_private.payroll_credit_counter_receipts r where r.school_id=b.school_id
    and r.employee_id=b.employee_id and r.month_start=b.month_start);
  result:=result||jsonb_build_object('payroll_credits',n);
 end if;
 return result;
end $$;

-- Only the caller's own credited bill can be acknowledged, and no amount or
-- payment details leave this endpoint. Idempotent for a bill already seen.
create function public.schools_acknowledge_payroll_credit(p_school_id uuid,p_month date)
returns boolean language plpgsql security definer set search_path='' as $$
declare actor uuid:=auth.uid(); inserted integer;
begin
 if actor is null or not coalesce(schools_private.has_role(p_school_id),false)
  or not exists(select from public.school_memberships m where m.school_id=p_school_id and m.user_id=actor and m.active
    and m.role not in ('student','parent')) then
  raise exception 'School employee authorization required' using errcode='42501';
 end if;
 if p_month is null or not isfinite(p_month) or date_trunc('month',p_month::timestamp)::date<>p_month then
  raise exception 'Choose a valid payroll month' using errcode='22023';
 end if;
 insert into schools_private.payroll_credit_counter_receipts(school_id,employee_id,month_start)
 select b.school_id,b.employee_id,b.month_start from schools_private.monthly_salary_bills b
  cross join schools_private.payroll_credit_counter_config cfg
  where b.school_id=p_school_id and b.employee_id=actor and b.month_start=p_month and b.credited_at>=cfg.initialized_at
   and b.credited_at<=statement_timestamp()
 on conflict do nothing;
 get diagnostics inserted=row_count;
 return inserted>0 or exists(select from schools_private.payroll_credit_counter_receipts r
   where r.school_id=p_school_id and r.employee_id=actor and r.month_start=p_month);
end $$;
revoke all on function public.schools_pending_navigation_counts(uuid,uuid),public.schools_acknowledge_payroll_credit(uuid,date)
 from public,anon,authenticated,service_role;
grant execute on function public.schools_pending_navigation_counts(uuid,uuid),public.schools_acknowledge_payroll_credit(uuid,date)
 to authenticated;
notify pgrst,'reload schema';
commit;
