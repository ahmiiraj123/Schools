begin;
create table public.school_settings(
 school_id uuid primary key references public.schools(id), timezone text not null, currency text not null check(currency ~ '^[A-Z]{3}$'),
 language text not null check(language ~ '^[a-z]{2,3}(-[A-Z]{2})?$'),
 brand_name text not null check(length(brand_name) between 1 and 120), website_url text,
 updated_at timestamptz not null default now(),
 constraint school_settings_https_only check(website_url is null or (
 length(website_url) <= 250 and website_url ~ '^https://[A-Za-z0-9][A-Za-z0-9.-]*[.][A-Za-z]{2,63}(/[A-Za-z0-9._~/%?&=+#-]*)?$'
 )));
create table public.school_academic_years(
 school_id uuid not null references public.schools(id), id uuid not null default gen_random_uuid(),
 name text not null check(length(name) between 1 and 80), starts_on date not null, ends_on date not null,
 primary key(school_id,id), unique(school_id,name),
 check(isfinite(starts_on) and isfinite(ends_on) and ends_on>=starts_on));
create index school_academic_years_dates on public.school_academic_years(school_id,starts_on);
create table public.school_terms(
 school_id uuid not null, id uuid not null default gen_random_uuid(), year_id uuid not null,
 name text not null check(length(name) between 1 and 80), starts_on date not null, ends_on date not null,
 primary key(school_id,id), unique(school_id,year_id,name),
 foreign key(school_id,year_id) references public.school_academic_years(school_id,id),
 check(isfinite(starts_on) and isfinite(ends_on) and ends_on>=starts_on));
create index school_terms_year_dates on public.school_terms(school_id,year_id,starts_on);

alter table public.school_settings enable row level security;
revoke all on public.school_settings from public,anon,authenticated;
grant select on public.school_settings to authenticated;
create policy school_settings_read on public.school_settings for select to authenticated using(schools_private.has_role(school_id));
alter table public.school_academic_years enable row level security;
revoke all on public.school_academic_years from public,anon,authenticated;
grant select on public.school_academic_years to authenticated;
create policy school_academic_years_read on public.school_academic_years for select to authenticated using(schools_private.has_role(school_id));
alter table public.school_terms enable row level security;
revoke all on public.school_terms from public,anon,authenticated;
grant select on public.school_terms to authenticated;
create policy school_terms_read on public.school_terms for select to authenticated using(schools_private.has_role(school_id));

create function schools_private.require_school_editor(p_school_id uuid,p_owner_only boolean)
returns void language plpgsql set search_path='' as $$
begin
 -- Lock the same tenant row in every calendar writer, so concurrent writers cannot overlap.
 perform 1 from public.schools where id=p_school_id and status='active' for update;
 if not found or not schools_private.has_role(p_school_id,
  case when p_owner_only then array['owner']::public.school_role[]
  else array['owner','principal','vice_principal','administrator']::public.school_role[] end)
 then raise exception 'Active school editor authorization required' using errcode='42501'; end if;
end;
$$;
revoke all on function schools_private.require_school_editor(uuid,boolean) from public,anon,authenticated;

create function schools_private.save_branch(p_school_id uuid,p_name text,p_branch_id uuid default null) returns uuid
language plpgsql security definer set search_path='' as $$
declare v_id uuid; begin
 perform schools_private.require_school_editor(p_school_id,true);
 if p_branch_id is null then
  insert into public.school_branches(school_id,name) values(p_school_id,trim(p_name)) returning id into v_id;
 else
  update public.school_branches set name=trim(p_name) where school_id=p_school_id and id=p_branch_id and name is distinct from trim(p_name) returning id into v_id;
  if not found then raise exception 'Branch missing or unchanged'; end if;
 end if;
 perform schools_private.log_write(p_school_id,'branch.save',v_id); return v_id;
end;
$$;
create function public.schools_save_branch(p_school_id uuid,p_name text,p_branch_id uuid default null) returns uuid
language sql security invoker set search_path='' as $$
 select schools_private.save_branch(p_school_id,p_name,p_branch_id);
$$;
revoke all on function schools_private.save_branch(uuid,text,uuid),public.schools_save_branch(uuid,text,uuid) from public,anon,authenticated;
grant execute on function schools_private.save_branch(uuid,text,uuid),public.schools_save_branch(uuid,text,uuid) to authenticated;

create function schools_private.save_settings(p_school_id uuid,p_timezone text,p_currency text,p_language text,p_brand_name text,p_website_url text default null) returns void
language plpgsql security definer set search_path='' as $$
begin
 perform schools_private.require_school_editor(p_school_id,true);
 if not exists(select 1 from pg_catalog.pg_timezone_names tz where tz.name = p_timezone) then raise exception 'Use a recognized IANA time zone'; end if;
 insert into public.school_settings as s(school_id,timezone,currency,language,brand_name,website_url)
 values(p_school_id,p_timezone,upper(trim(p_currency)),trim(p_language),trim(p_brand_name),nullif(trim(p_website_url),''))
 on conflict(school_id) do update set timezone=excluded.timezone,currency=excluded.currency,language=excluded.language,brand_name=excluded.brand_name,website_url=excluded.website_url,updated_at=now()
 where (s.timezone,s.currency,s.language,s.brand_name,s.website_url) is distinct from (excluded.timezone,excluded.currency,excluded.language,excluded.brand_name,excluded.website_url);
 if not found then raise exception 'School settings unchanged'; end if;
 perform schools_private.log_write(p_school_id,'settings.save',p_school_id);
end;
$$;
create function public.schools_save_settings(p_school_id uuid,p_timezone text,p_currency text,p_language text,p_brand_name text,p_website_url text default null) returns void
language sql security invoker set search_path='' as $$
 select schools_private.save_settings(p_school_id,p_timezone,p_currency,p_language,p_brand_name,p_website_url);
$$;
revoke all on function schools_private.save_settings(uuid,text,text,text,text,text),public.schools_save_settings(uuid,text,text,text,text,text) from public,anon,authenticated;
grant execute on function schools_private.save_settings(uuid,text,text,text,text,text),public.schools_save_settings(uuid,text,text,text,text,text) to authenticated;

create function schools_private.save_academic_year(p_school_id uuid,p_name text,p_starts_on date,p_ends_on date,p_year_id uuid default null) returns uuid
language plpgsql security definer set search_path='' as $$
declare v_id uuid; begin
 perform schools_private.require_school_editor(p_school_id,false);
 if p_starts_on is null or p_ends_on is null or not isfinite(p_starts_on) or not isfinite(p_ends_on) or p_ends_on<p_starts_on then raise exception 'Invalid year dates'; end if;
 if exists(select 1 from public.school_academic_years y where y.school_id=p_school_id and y.id is distinct from p_year_id and y.starts_on<=p_ends_on and y.ends_on>=p_starts_on)
 then raise exception 'The academic year overlaps another year'; end if;
 if p_year_id is null then
  insert into public.school_academic_years(school_id,name,starts_on,ends_on)
  values(p_school_id,trim(p_name),p_starts_on,p_ends_on) returning id into v_id;
 else
  if exists(select 1 from public.school_terms t where t.school_id=p_school_id and t.year_id=p_year_id and (t.starts_on<p_starts_on or t.ends_on>p_ends_on)) then raise exception 'Existing terms must stay within their academic year'; end if;
  update public.school_academic_years set name=trim(p_name),starts_on=p_starts_on,ends_on=p_ends_on
  where school_id=p_school_id and id=p_year_id and (name,starts_on,ends_on) is distinct from (trim(p_name),p_starts_on,p_ends_on) returning id into v_id;
  if not found then raise exception 'Academic year missing or unchanged'; end if;
 end if;
 perform schools_private.log_write(p_school_id,'academic_year.save',v_id); return v_id;
end;
$$;
create function public.schools_save_academic_year(p_school_id uuid,p_name text,p_starts_on date,p_ends_on date,p_year_id uuid default null) returns uuid
language sql security invoker set search_path='' as $$
 select schools_private.save_academic_year(p_school_id,p_name,p_starts_on,p_ends_on,p_year_id);
$$;
revoke all on function schools_private.save_academic_year(uuid,text,date,date,uuid),public.schools_save_academic_year(uuid,text,date,date,uuid) from public,anon,authenticated;
grant execute on function schools_private.save_academic_year(uuid,text,date,date,uuid),public.schools_save_academic_year(uuid,text,date,date,uuid) to authenticated;

create function schools_private.save_term(p_school_id uuid,p_year_id uuid,p_name text,p_starts_on date,p_ends_on date,p_term_id uuid default null) returns uuid
language plpgsql security definer set search_path='' as $$
declare v_id uuid; begin
 perform schools_private.require_school_editor(p_school_id,false);
 if p_starts_on is null or p_ends_on is null or not isfinite(p_starts_on) or not isfinite(p_ends_on) or p_ends_on<p_starts_on then raise exception 'Invalid term dates'; end if;
 if not exists(select 1 from public.school_academic_years y where y.school_id=p_school_id and y.id=p_year_id and y.starts_on<=p_starts_on and y.ends_on>=p_ends_on)
 then raise exception 'Term must fall within its academic year'; end if;
 if exists(select 1 from public.school_terms t where t.school_id=p_school_id and t.year_id=p_year_id and t.id is distinct from p_term_id and t.starts_on<=p_ends_on and t.ends_on>=p_starts_on)
 then raise exception 'The term overlaps another term'; end if;
 if p_term_id is null then
  insert into public.school_terms(school_id,year_id,name,starts_on,ends_on) values(p_school_id,p_year_id,trim(p_name),p_starts_on,p_ends_on) returning id into v_id;
 else
  update public.school_terms set name=trim(p_name),starts_on=p_starts_on,ends_on=p_ends_on
  where school_id=p_school_id and year_id=p_year_id and id=p_term_id and (name,starts_on,ends_on) is distinct from (trim(p_name),p_starts_on,p_ends_on) returning id into v_id;
  if not found then raise exception 'Term missing or unchanged'; end if;
 end if;
 perform schools_private.log_write(p_school_id,'term.save',v_id); return v_id;
end;
$$;
create function public.schools_save_term(p_school_id uuid,p_year_id uuid,p_name text,p_starts_on date,p_ends_on date,p_term_id uuid default null) returns uuid
language sql security invoker set search_path='' as $$
 select schools_private.save_term(p_school_id,p_year_id,p_name,p_starts_on,p_ends_on,p_term_id);
$$;
revoke all on function schools_private.save_term(uuid,uuid,text,date,date,uuid),public.schools_save_term(uuid,uuid,text,date,date,uuid) from public,anon,authenticated;
grant execute on function schools_private.save_term(uuid,uuid,text,date,date,uuid),public.schools_save_term(uuid,uuid,text,date,date,uuid) to authenticated;
commit;
