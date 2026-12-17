begin;
create table schools_private.public_admissions_schedule(
 school_id uuid primary key references public.schools(id) on delete cascade,
 is_open boolean not null,
 next_opening_date date,
 check(next_opening_date is null or (not is_open and isfinite(next_opening_date)))
);
alter table schools_private.public_admissions_schedule enable row level security;
revoke all on schools_private.public_admissions_schedule from public,anon,authenticated,service_role;
create function public.schools_public_admissions_state(p_school_id uuid)
returns jsonb language sql stable security definer set search_path='' as $$
 select jsonb_build_object('open',coalesce(r.is_open,true),'nextOpeningDate',r.next_opening_date)
 from public.schools s left join schools_private.public_admissions_schedule r on r.school_id=s.id
 where s.id=p_school_id and s.status='active';
$$;
create function public.schools_public_admissions_schedule(p_school_id uuid,p_open boolean default null,p_next_opening_date date default null)
returns jsonb language plpgsql security definer set search_path='' as $$
declare state jsonb;
begin
 if auth.uid() is null or not coalesce(schools_private.has_role(p_school_id,array['owner','administrator']::public.school_role[]),false) then
  raise exception 'School admission settings access required' using errcode='42501';end if;
 state:=public.schools_public_admissions_state(p_school_id);
 if state is null then raise exception 'School not active' using errcode='42501';end if;
 if p_next_opening_date is not null and (p_open is distinct from false or not isfinite(p_next_opening_date)
  or p_next_opening_date<(statement_timestamp() at time zone 'Asia/Karachi')::date) then
   raise exception 'Enter a current or future date only when closing' using errcode='22023';end if;
 if p_open is not null then
  perform pg_advisory_xact_lock(hashtextextended('public_admissions:'||p_school_id::text,0));
  insert into schools_private.public_admissions_schedule(school_id,is_open,next_opening_date)
  values (p_school_id,p_open,p_next_opening_date) on conflict(school_id) do update
   set is_open=excluded.is_open,next_opening_date=excluded.next_opening_date;
  state:=public.schools_public_admissions_state(p_school_id);
 end if;
 return state;
end $$;
create or replace function public.schools_public_admission_write(p_school uuid,p_branch uuid,p_grade text,p_name text,p_email text)
returns jsonb language plpgsql security definer set search_path='' as $$
declare email text:=lower(btrim(p_email)); name text:=btrim(p_name); grade text:=btrim(p_grade);
begin
 if not exists(select from public.schools s join public.school_branches b on b.school_id=s.id where s.id=p_school and s.status='active' and s.name='Dawn Science School' and b.id=p_branch)
 or email is null or length(email)>254 or email !~ '^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$'
 or name is null or length(name) not between 2 and 100 or name ~ '[[:cntrl:]]'
 or grade is null or length(grade) not between 1 and 40 or grade ~ '[[:cntrl:]]'
 then raise exception 'Invalid request' using errcode='22023';end if;
 perform pg_advisory_xact_lock(hashtextextended('public_admissions:'||p_school::text,0));
 if exists(select from schools_private.public_admissions_schedule s where s.school_id=p_school and not s.is_open)
 then raise exception 'Public admissions are closed' using errcode='P4090';end if;
 if exists(select from schools_private.public_admissions a where a.school_id=p_school and a.branch_id=p_branch and a.contact_email=email and lower(a.intended_grade)=lower(grade) and a.created_at>statement_timestamp()-interval '7 days')
 then return '{"received":true}'::jsonb;end if;
 if (select count(*) from schools_private.public_admissions a where a.school_id=p_school and a.created_at>statement_timestamp()-interval '24 hours')>=100
 or (select count(*) from schools_private.public_admissions a where a.school_id=p_school and a.contact_email=email and a.created_at>statement_timestamp()-interval '24 hours')>=5
 then raise exception 'Intake limit reached' using errcode='54000';end if;
 insert into schools_private.public_admissions(school_id,branch_id,intended_grade,contact_name,contact_email) values(p_school,p_branch,grade,name,email);
 return '{"received":true}'::jsonb;
end $$;

revoke all on function public.schools_public_admissions_state(uuid),public.schools_public_admissions_schedule(uuid,boolean,date) from public,anon,authenticated,service_role;
grant execute on function public.schools_public_admissions_state(uuid) to service_role;
grant execute on function public.schools_public_admissions_schedule(uuid,boolean,date) to authenticated;
notify pgrst,'reload schema';
commit;
