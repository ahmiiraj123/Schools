begin;
-- Extend salary settings only. No existing rates, templates, payroll runs, or payslips are rewritten.
alter table schools_private.teacher_pay_rules
 drop constraint teacher_pay_rules_basis_check,
 add constraint teacher_pay_rules_basis_check check(basis in ('monthly','per_hour','per_day','per_period'));
create or replace function schools_private.save_teacher_pay_rule(tenant uuid,teacher uuid,pay_basis text,amount bigint,currency_code text)
returns jsonb language plpgsql security definer set search_path='' as $$
declare v_code text:=upper(btrim(currency_code));
begin
 if not coalesce(schools_private.payroll_manager(tenant),false) then
  raise exception 'Payroll access required' using errcode='42501';
 end if;
 if pay_basis is null or pay_basis not in ('monthly','per_hour','per_day','per_period') or amount is null or amount not between 1 and 1000000000000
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
commit;
