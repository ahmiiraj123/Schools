begin;

-- Store a teacher's chosen pay basis and negotiated rate. These settings do not
-- open payroll periods, calculate pay, update payroll lines or move money.
create table schools_private.teacher_pay_rules (
 school_id uuid not null,
 teacher_id uuid not null,
 teacher_role public.school_role generated always as ('teacher'::public.school_role) stored,
 basis text not null check(basis in ('per_day','per_period')),
 rate_minor bigint not null check(rate_minor between 1 and 1000000000000),
 currency text not null references schools_private.fee_currencies(code),
 updated_at timestamptz not null default statement_timestamp(),
 primary key(school_id,teacher_id),
 foreign key(school_id,teacher_id,teacher_role)
  references public.school_memberships(school_id,user_id,role) on delete cascade
);
alter table schools_private.teacher_pay_rules enable row level security;
revoke all on schools_private.teacher_pay_rules from public,anon,authenticated,service_role;

create function schools_private.teacher_pay_rule(tenant uuid,teacher uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare result jsonb;
begin
 if not coalesce(schools_private.payroll_manager(tenant),false) then
  raise exception 'Payroll access required' using errcode='42501';
 end if;
 if not exists(select from public.school_memberships m where m.school_id=tenant and m.user_id=teacher
  and m.role='teacher' and m.active) then raise exception 'Active school teacher not found' using errcode='22023';end if;
 select jsonb_build_object('configured',p.teacher_id is not null,'basis',p.basis,'rate_minor',p.rate_minor,
    'currency',p.currency,'minor_digits',c.digits,'updated_at',p.updated_at,
    'school_currency',(select cur.code from public.school_settings s join schools_private.fee_currencies cur on cur.code=s.currency where s.school_id=tenant))
 into result from (select teacher as teacher_id) x left join schools_private.teacher_pay_rules p
  on p.school_id=tenant and p.teacher_id=x.teacher_id left join schools_private.fee_currencies c on c.code=p.currency;
 return result;
end $$;

create function schools_private.save_teacher_pay_rule(tenant uuid,teacher uuid,pay_basis text,amount bigint,currency_code text)
returns jsonb language plpgsql security definer set search_path='' as $$
declare v_code text:=upper(btrim(currency_code));
begin
 if not coalesce(schools_private.payroll_manager(tenant),false) then
  raise exception 'Payroll access required' using errcode='42501';
 end if;
 if pay_basis is null or pay_basis not in ('per_day','per_period') or amount is null or amount not between 1 and 1000000000000
   or not exists(select from schools_private.fee_currencies c where c.code=v_code) then
  raise exception 'Choose a pay basis, supported currency and positive amount' using errcode='22023';
 end if;
 perform 1 from public.school_memberships m where m.school_id=tenant and m.user_id=teacher and m.role='teacher' and m.active for share;
 if not found then raise exception 'Active school teacher not found' using errcode='22023';end if;
 insert into schools_private.teacher_pay_rules as rule(school_id,teacher_id,basis,rate_minor,currency)
 values(tenant,teacher,pay_basis,amount,v_code)
 on conflict(school_id,teacher_id) do update
  set basis=excluded.basis,rate_minor=excluded.rate_minor,currency=excluded.currency,updated_at=statement_timestamp()
  where (rule.basis,rule.rate_minor,rule.currency) is distinct from (excluded.basis,excluded.rate_minor,excluded.currency);
 if found then perform schools_private.log_write(tenant,'payroll.teacher_pay_rule_saved',teacher);end if;
 return schools_private.teacher_pay_rule(tenant,teacher);
end $$;

create function schools_private.teacher_pay_rule_options(tenant uuid,query text,max_rows integer,page_offset integer)
returns table(user_id uuid,display_name text) language plpgsql stable security definer set search_path='' as $$
begin
 if not coalesce(schools_private.payroll_manager(tenant),false) then
  raise exception 'Payroll access required' using errcode='42501';
 end if;
 if max_rows is null or max_rows not between 1 and 100 or page_offset is null or page_offset not between 0 and 100000
  or char_length(coalesce(query,''))>120 then raise exception 'Invalid teacher search' using errcode='22023';end if;
 return query
 select m.user_id,coalesce(nullif(btrim(d.display_name),''),case when u.email_confirmed_at is not null then nullif(btrim(u.email),'') end,'Teacher')
 from public.school_memberships m join auth.users u on u.id=m.user_id
 left join public.school_staff_directory d on (d.school_id,d.user_id)=(m.school_id,m.user_id)
 where m.school_id=tenant and m.role='teacher' and m.active
  and u.deleted_at is null and (u.banned_until is null or u.banned_until<=statement_timestamp())
  and strpos(lower(coalesce(nullif(btrim(d.display_name),''),case when u.email_confirmed_at is not null then nullif(btrim(u.email),'') end,'Teacher')),
             lower(btrim(coalesce(query,''))))>0
 order by 2,m.user_id limit max_rows offset page_offset;
end $$;

create function public.schools_teacher_pay_rule(p_school_id uuid,p_teacher_id uuid)
returns jsonb language sql stable security invoker set search_path='' as $$
 select schools_private.teacher_pay_rule(p_school_id,p_teacher_id)
$$;
create function public.schools_save_teacher_pay_rule(p_school_id uuid,p_teacher_id uuid,p_basis text,p_rate_minor bigint,p_currency text)
returns jsonb language sql security invoker set search_path='' as $$
 select schools_private.save_teacher_pay_rule(p_school_id,p_teacher_id,p_basis,p_rate_minor,p_currency)
$$;
create function public.schools_teacher_pay_rule_options(p_school_id uuid,p_search text default '',p_limit integer default 50,p_offset integer default 0)
returns table(user_id uuid,display_name text) language sql stable security invoker set search_path='' as $$
 select * from schools_private.teacher_pay_rule_options(p_school_id,p_search,p_limit,p_offset)
$$;
revoke all on function schools_private.teacher_pay_rule(uuid,uuid),schools_private.save_teacher_pay_rule(uuid,uuid,text,bigint,text),
 schools_private.teacher_pay_rule_options(uuid,text,integer,integer),public.schools_teacher_pay_rule(uuid,uuid),
 public.schools_save_teacher_pay_rule(uuid,uuid,text,bigint,text),public.schools_teacher_pay_rule_options(uuid,text,integer,integer)
 from public,anon,authenticated,service_role;
grant execute on function schools_private.teacher_pay_rule(uuid,uuid),schools_private.save_teacher_pay_rule(uuid,uuid,text,bigint,text),
 schools_private.teacher_pay_rule_options(uuid,text,integer,integer),public.schools_teacher_pay_rule(uuid,uuid),
 public.schools_save_teacher_pay_rule(uuid,uuid,text,bigint,text),public.schools_teacher_pay_rule_options(uuid,text,integer,integer) to authenticated;
commit;
