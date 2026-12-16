begin;
-- Seed only verified active employees on their first self-service clock-in.
-- The lock is shared with staff leave and the directory row is never overwritten.
create function schools_private.ensure_clock_staff_identity(t uuid) returns text
language plpgsql security definer set search_path='' as $$
declare actor uuid:=auth.uid(); v_name text; staff public.school_role;
 supported constant public.school_role[]:=array['owner','principal','vice_principal','administrator','receptionist',
  'accountant','hr_manager','teacher','librarian','transport_manager','driver','exam_officer','support_staff','nurse']::public.school_role[];
begin
 if actor is null or not coalesce(schools_private.has_role(t,supported),false)
  or (coalesce(schools_private.has_role(t,array['teacher']::public.school_role[]),false)
   and not coalesce(schools_private.has_role(t,array['owner','principal','vice_principal','administrator']::public.school_role[]),false)
   and exists(select from schools_private.teacher_panel_preferences p where p.school_id=t and p.teacher_user_id=actor and not coalesce('staff_time'=any(p.panels),false)))
 then return null; end if;
 v_name:=schools_private.staff_time_identity(t);
 if v_name is not null then return v_name;end if;
 if not exists(select from auth.users u where u.id=actor and u.email_confirmed_at is not null and u.deleted_at is null
   and (u.banned_until is null or u.banned_until<=statement_timestamp())) then return null;end if;
 perform pg_advisory_xact_lock(hashtextextended(t::text||':'||actor::text,7125));
 v_name:=schools_private.staff_time_identity(t);
 if v_name is not null then return v_name;end if;
 if exists(select from public.school_staff_directory where school_id=t and user_id=actor) then return null;end if;
 select m.role into staff from public.school_memberships m where m.school_id=t and m.user_id=actor
  and m.active and m.role=any(supported) order by case m.role when 'teacher' then 0 else 1 end,m.role limit 1 for share;
 if staff is null then return null;end if;
 insert into public.school_staff_directory(school_id,user_id,staff_role,display_name)
 values(t,actor,staff,initcap(replace(staff::text,'_',' '))) on conflict(school_id,user_id) do nothing;
 return schools_private.staff_time_identity(t);
end $$;
revoke all on function schools_private.ensure_clock_staff_identity(uuid) from public,anon,authenticated;
create or replace function public.schools_staff_clock_in(p_school_id uuid,p_request_id uuid) returns uuid
language plpgsql security definer set search_path='' as $$
declare v_user uuid:=auth.uid();v_name text;v_id uuid;
begin
 if p_request_id is null then raise exception 'Missing request key' using errcode='22023'; end if;
 v_name:=schools_private.ensure_clock_staff_identity(p_school_id);
 if v_name is null then raise exception 'Active staff registration required' using errcode='42501'; end if;
 perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(p_school_id::text||':staff-time:'||v_user::text,0));
 select id into v_id from public.school_staff_time_entries where school_id=p_school_id and employee_id=v_user and clock_in_request_id=p_request_id;
 if found then return v_id; end if;
 if exists(select 1 from public.school_staff_time_entries where school_id=p_school_id and employee_id=v_user and clocked_out_at is null)
 then raise exception 'Clock out of the active shift first' using errcode='22023'; end if;
 insert into public.school_staff_time_entries(school_id,employee_id,employee_name,clocked_in_at,clock_in_request_id)
 values(p_school_id,v_user,v_name,clock_timestamp(),p_request_id) returning id into v_id;
 perform schools_private.log_write(p_school_id,'staff_time.clocked_in',v_id);
 return v_id;
end $$;
create table schools_private.staff_time_import_format (
 school_id uuid primary key references public.schools(id),
 fields jsonb not null
);
alter table schools_private.staff_time_import_format enable row level security;
revoke all on schools_private.staff_time_import_format from public,anon,authenticated;
create function public.schools_staff_time_import_format(p_school_id uuid,p_fields jsonb default null) returns jsonb
language plpgsql security definer set search_path='' as $$
declare v_fields jsonb;
begin
 if auth.uid() is null or not coalesce(schools_private.has_role(p_school_id,array['owner','administrator','hr_manager']::public.school_role[]),false)
 then raise exception 'Staff time import access denied' using errcode='42501'; end if;
 if p_fields is not null then
  if jsonb_typeof(p_fields)<>'object' or not(coalesce(p_fields->>'delimiter','') in ('comma','semicolon','tab'))
   or exists(select 1 from unnest(array['staff','start','end']) k where coalesce(length(btrim(p_fields->>k)),0) not between 1 and 120)
   or (select count(distinct lower(btrim(p_fields->>k))) from unnest(array['staff','start','end']) k)<>3
  then raise exception 'Choose distinct staff, clock-in and clock-out columns' using errcode='22023';end if;
  insert into schools_private.staff_time_import_format(school_id,fields) values(p_school_id,
    jsonb_build_object('staff',btrim(p_fields->>'staff'),'start',btrim(p_fields->>'start'),'end',btrim(p_fields->>'end'),'delimiter',p_fields->>'delimiter'))
  on conflict(school_id) do update set fields=excluded.fields;
 end if;
 select fields into v_fields from schools_private.staff_time_import_format where school_id=p_school_id;
 return v_fields;
end $$;
create function public.schools_import_staff_time(p_school_id uuid,p_rows jsonb,p_confirm boolean default false) returns jsonb
language plpgsql security definer set search_path='' as $$
declare
 actor uuid:=auth.uid(); entry jsonb; item_no integer:=0; who uuid; matches integer; label text;
 starts timestamptz; ends timestamptz; verdict text; ledger_id uuid;
 decisions jsonb:='[]'::jsonb; accepted jsonb:='[]'::jsonb; now_at timestamptz:=clock_timestamp();
begin
 if actor is null or not coalesce(schools_private.has_role(p_school_id,array['owner','administrator','hr_manager']::public.school_role[]),false)
 then raise exception 'Staff time import access denied' using errcode='42501';end if;
 if jsonb_typeof(p_rows) is distinct from 'array' or pg_column_size(p_rows)>120000 or p_confirm is null then raise exception 'Invalid timing batch' using errcode='22023';end if;
 if jsonb_array_length(p_rows) not between 1 and 100 then raise exception 'Use between 1 and 100 timing rows' using errcode='22023';end if;
 if p_confirm then perform pg_advisory_xact_lock(hashtextextended(p_school_id::text||':staff-time-import',0));end if;
 for entry in select value from jsonb_array_elements(p_rows) loop
  item_no:=item_no+1; verdict:='invalid';label:=null;who:=null;
  if coalesce(length(entry->>'staff'),0) not between 1 and 254
   or coalesce(entry->>'start','')!~'^20[0-9]{2}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}\.[0-9]{3}Z$'
   or coalesce(entry->>'end','')!~'^20[0-9]{2}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}\.[0-9]{3}Z$' then
   decisions:=decisions||jsonb_build_array(jsonb_build_object('index',item_no,'status',verdict));continue;
  end if;
  begin starts:=(entry->>'start')::timestamptz; ends:=(entry->>'end')::timestamptz;
  exception when invalid_datetime_format or datetime_field_overflow then
   decisions:=decisions||jsonb_build_array(jsonb_build_object('index',item_no,'status',verdict));continue;
  end;
  if ends<=starts or ends>now_at or ends-starts>interval '24 hours' then
   decisions:=decisions||jsonb_build_array(jsonb_build_object('index',item_no,'status',verdict));continue;
  end if;
  select count(*),min(d.user_id::text)::uuid,min(d.display_name) into matches,who,label
  from public.school_staff_directory d join public.school_memberships m
   on m.school_id=d.school_id and m.user_id=d.user_id and m.role=d.staff_role and m.active
  join auth.users u on u.id=d.user_id and u.deleted_at is null and (u.banned_until is null or u.banned_until<=statement_timestamp())
  where d.school_id=p_school_id and d.staff_role not in ('student','parent')
   and (d.user_id::text=lower(btrim(entry->>'staff')) or (u.email_confirmed_at is not null and lower(u.email)=lower(btrim(entry->>'staff'))));
  if matches<>1 then verdict:='unmatched';label:=null;
  elsif who=actor then verdict:='self';
  elsif p_confirm and (entry->>'employee') is distinct from who::text then verdict:='changed';
  else
   if p_confirm then perform pg_advisory_xact_lock(hashtextextended(p_school_id::text||':staff-time:'||who::text,0));end if;
   if exists(select from public.school_staff_time_entries x where x.school_id=p_school_id and x.employee_id=who and x.clocked_in_at=starts and x.clocked_out_at=ends)
    or exists(select from jsonb_to_recordset(accepted) a(id uuid,i timestamptz,o timestamptz) where a.id=who and a.i=starts and a.o=ends)
   then verdict:='duplicate';
   elsif exists(select from public.school_staff_time_entries x where x.school_id=p_school_id and x.employee_id=who and x.clocked_in_at<ends and coalesce(x.clocked_out_at,'infinity'::timestamptz)>starts)
    or exists(select from jsonb_to_recordset(accepted) a(id uuid,i timestamptz,o timestamptz) where a.id=who and a.i<ends and a.o>starts)
   then verdict:='overlap';
   else
    verdict:='ready';
    accepted:=accepted||jsonb_build_array(jsonb_build_object('id',who,'i',starts,'o',ends));
    if p_confirm then
     insert into public.school_staff_time_entries(school_id,employee_id,employee_name,clocked_in_at,clocked_out_at,clock_in_request_id,clock_out_request_id)
      values(p_school_id,who,label,starts,ends,gen_random_uuid(),gen_random_uuid()) returning id into ledger_id;
     perform schools_private.log_write(p_school_id,'staff_time.csv_imported',ledger_id);
     verdict:='imported';
    end if;
   end if;
  end if;
  decisions:=decisions||jsonb_build_array(jsonb_build_object('index',item_no,'status',verdict,'employee_name',label,'employee',case when verdict='ready' then who else null end));
 end loop;
 return decisions;
end $$;
revoke all on function public.schools_staff_time_import_format(uuid,jsonb),public.schools_import_staff_time(uuid,jsonb,boolean) from public,anon,authenticated;
grant execute on function public.schools_staff_time_import_format(uuid,jsonb),public.schools_import_staff_time(uuid,jsonb,boolean) to authenticated;
commit;
