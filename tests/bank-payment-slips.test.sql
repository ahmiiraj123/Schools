\set ON_ERROR_STOP on
create role anon;
create role authenticated;
create role service_role;
create schema auth;
create schema schools_private;
create type public.school_role as enum ('parent','owner','administrator','accountant');
create function auth.uid() returns uuid language sql stable as
$$select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid$$;
create function auth.jwt() returns jsonb language sql stable as
$$select jsonb_build_object('aal',current_setting('request.jwt.claim.aal',true))$$;
create table public.schools(id uuid primary key,name text,status text);
create table public.school_memberships(school_id uuid,user_id uuid,role public.school_role,active boolean);
create table schools_private.guardians(school_id uuid,student_id uuid,guardian_user_id uuid);
create function schools_private.has_role(tenant uuid,roles public.school_role[] default null)
returns boolean language sql stable security definer set search_path='' as $$
select exists(select 1 from public.school_memberships m join public.schools s on s.id=m.school_id
 where m.school_id=tenant and m.user_id=(select auth.uid()) and m.active and s.status='active' and (roles is null or m.role=any(roles)));
$$;
create function schools_private.can_read_fee(p_school uuid,p_student uuid)
returns boolean language sql stable security definer set search_path='' as $$
select schools_private.has_role(p_school,array['owner','administrator','accountant']::public.school_role[])
or (schools_private.has_role(p_school,array['parent']::public.school_role[]) and exists(
select 1 from schools_private.guardians g where g.school_id=p_school and g.student_id=p_student and g.guardian_user_id=(select auth.uid())));
$$;
create table public.school_fee_invoices(school_id uuid,id uuid,student_id uuid,label text,
  currency text,amount_minor bigint,due_date date,primary key(school_id,id));
create table public.school_fee_payments(school_id uuid,invoice_id uuid,amount_minor bigint);
create view public.school_fee_balances as select i.*,
 i.amount_minor-coalesce((select sum(p.amount_minor) from public.school_fee_payments p where p.school_id=i.school_id and p.invoice_id=i.id),0)::bigint as outstanding_minor from public.school_fee_invoices i;
create table schools_private.audit(tenant uuid, action text, target uuid);
create function schools_private.log_write(t uuid,a text,target uuid)
returns void language sql as $$insert into schools_private.audit values(t,a,target)$$;
insert into public.schools values
('10000000-0000-0000-0000-000000000001','Test School','active'),
('10000000-0000-0000-0000-000000000002','Other School','active');
insert into public.school_memberships values
('10000000-0000-0000-0000-000000000001','40000000-0000-0000-0000-000000000001','owner',true),
('10000000-0000-0000-0000-000000000001','40000000-0000-0000-0000-000000000002','parent',true),
('10000000-0000-0000-0000-000000000002','40000000-0000-0000-0000-000000000002','parent',true),
('10000000-0000-0000-0000-000000000001','40000000-0000-0000-0000-000000000003','accountant',true);
insert into schools_private.guardians values
('10000000-0000-0000-0000-000000000001','30000000-0000-0000-0000-000000000001','40000000-0000-0000-0000-000000000002');
insert into public.school_fee_invoices values
('10000000-0000-0000-0000-000000000001','20000000-0000-0000-0000-000000000001','30000000-0000-0000-0000-000000000001','Spring','GBP',12900,'2030-01-01'),
('10000000-0000-0000-0000-000000000001','20000000-0000-0000-0000-000000000002','30000000-0000-0000-0000-000000000001','Summer','USD',12900,'2030-01-01'),
('10000000-0000-0000-0000-000000000001','20000000-0000-0000-0000-000000000003','30000000-0000-0000-0000-000000000001','Autumn','GBP',2500,'2030-01-01'),
('10000000-0000-0000-0000-000000000002','20000000-0000-0000-0000-000000000001','30000000-0000-0000-0000-000000000001','Other','GBP',3500,'2030-01-01');
insert into public.school_fee_payments values
('10000000-0000-0000-0000-000000000001','20000000-0000-0000-0000-000000000001',2500),
('10000000-0000-0000-0000-000000000001','20000000-0000-0000-0000-000000000003',2500);
\ir ../supabase/migrations/20261216001000_bank_payment_slips.sql

begin;
set local role authenticated;
do $$
declare school uuid := '10000000-0000-0000-0000-000000000001';
 other uuid := '10000000-0000-0000-0000-000000000002';
 invoice uuid := '20000000-0000-0000-0000-000000000001'; j jsonb; ref text;
begin
 perform set_config('request.jwt.claim.sub','40000000-0000-0000-0000-000000000001',true);
 perform set_config('request.jwt.claim.aal','aal1',true);
 if public.schools_get_bank_payment_slip(school,invoice)->>'configured' is distinct from 'false' then raise exception 'Unexpected default'; end if;
 begin
   perform public.schools_save_bank_payment_settings(school,'Test Only','00-00-00','00000000',null);
   raise exception 'AAL1 allowed'; exception when insufficient_privilege then null;
 end;
 perform set_config('request.jwt.claim.aal','aal2',true);
 j:=public.schools_save_bank_payment_settings(school,'Test Only','00-00-00','00000000',null);
 if j->>'configured' is distinct from 'true' or j->>'account_number' is distinct from '00000000' then raise exception 'Settings did not save'; end if;
 perform set_config('request.jwt.claim.sub','40000000-0000-0000-0000-000000000003',true);
 begin
   perform public.schools_save_bank_payment_settings(school,'Changed','00-00-00','00000000',null);
   raise exception 'Accountant edited bank details'; exception when insufficient_privilege then null;
 end;
 if public.schools_get_bank_payment_slip(school,invoice)->>'configured' is distinct from 'true' then raise exception 'Permitted staff denied'; end if;
 perform set_config('request.jwt.claim.sub','40000000-0000-0000-0000-000000000002',true);
 perform set_config('request.jwt.claim.aal','aal1',true);
 j:=public.schools_get_bank_payment_slip(school,invoice);
 ref:=j->>'reference';
 if ref is null or ref !~ '^SCH[0-9]{15}$' or j->>'invoice_id' is distinct from invoice::text or
    j->>'outstanding_minor' is distinct from '10400' or j->>'recipient_name' is distinct from 'Test Only' then raise exception 'Incorrect guardian slip'; end if;
 if public.schools_get_bank_payment_slip(school,invoice)->>'reference' is distinct from ref then raise exception 'Unstable reference'; end if;
 j:=public.schools_get_bank_payment_slip(school,'20000000-0000-0000-0000-000000000002');
 if j->>'configured' is distinct from 'false' or j->>'account_number' is not null then raise exception 'USD bank data disclosed'; end if;
 j:=public.schools_get_bank_payment_slip(school,'20000000-0000-0000-0000-000000000003');
 if j->>'configured' is distinct from 'false' or j->>'account_number' is not null then raise exception 'Paid invoice bank data disclosed'; end if;
 begin
   perform public.schools_get_bank_payment_slip(other,invoice);
   raise exception 'Cross-tenant slip'; exception when insufficient_privilege then null;
 end;
 begin
   perform public.schools_get_bank_payment_settings(school);
   raise exception 'Parent settings exposed'; exception when insufficient_privilege then null;
 end;
 perform set_config('request.jwt.claim.sub','40000000-0000-0000-0000-000000000001',true);
 perform set_config('request.jwt.claim.aal','aal2',true);
 perform public.schools_save_bank_payment_settings(school,null,null,null,null);
 j:=public.schools_get_bank_payment_slip(school,invoice);
 if j->>'configured' is distinct from 'false' or j->>'account_number' is not null then raise exception 'Disabled bank leaked'; end if;
end $$;
set local role anon;
do $$begin
 begin
   perform public.schools_get_bank_payment_slip(null,null);
   raise exception 'Anonymous RPC allowed'; exception when insufficient_privilege then null;
 end;
end $$;
reset role;
do $$begin
 if (select array_agg(action order by action) from schools_private.audit) is distinct from array['fee.bank.disable','fee.bank.save'] then
  raise exception 'Audit actions missing'; end if;
 if (select count(*) from public.school_fee_payments)<>2 then raise exception 'Payment ledger modified'; end if;
end $$;
rollback;
