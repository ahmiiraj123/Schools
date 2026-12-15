do $$
begin
 if exists(select 1 from pg_proc p join pg_namespace n on n.oid=p.pronamespace where n.nspname='schools_private' and p.proname in ('schools_assign_plan','schools_issue_fee','schools_library_add_copy','schools_library_add_title','schools_library_checkout','schools_library_return','schools_list_plan_assignments','schools_list_plans','schools_record_fee_payment','schools_save_plan','schools_set_plan_status','schools_transport_add_route','schools_transport_add_stop','schools_transport_assign','schools_transport_unassign')) then
  raise exception 'A private implementation already uses one of these exact names';
 end if;
end $$;
alter function public.schools_assign_plan(uuid,uuid,date,date,boolean) set schema schools_private;
revoke all on function schools_private.schools_assign_plan(uuid,uuid,date,date,boolean) from public, anon, authenticated;
grant execute on function schools_private.schools_assign_plan(uuid,uuid,date,date,boolean) to authenticated;
create function public.schools_assign_plan(p_school_id uuid, p_plan_id uuid, p_starts_on date, p_ends_on date, p_trial boolean) returns uuid language sql volatile security invoker set search_path='' as $$
select schools_private.schools_assign_plan($1,$2,$3,$4,$5);
$$;
revoke all on function public.schools_assign_plan(uuid,uuid,date,date,boolean) from public, anon, authenticated;
grant execute on function public.schools_assign_plan(uuid,uuid,date,date,boolean) to authenticated;

alter function public.schools_issue_fee(uuid,uuid,text,text,bigint,date,uuid) set schema schools_private;
revoke all on function schools_private.schools_issue_fee(uuid,uuid,text,text,bigint,date,uuid) from public, anon, authenticated;
grant execute on function schools_private.schools_issue_fee(uuid,uuid,text,text,bigint,date,uuid) to authenticated;
create function public.schools_issue_fee(p_school_id uuid, p_student_id uuid, p_label text, p_currency text, p_amount_minor bigint, p_due_date date, p_request_id uuid) returns uuid language sql volatile security invoker set search_path='' as $$
select schools_private.schools_issue_fee($1,$2,$3,$4,$5,$6,$7);
$$;
revoke all on function public.schools_issue_fee(uuid,uuid,text,text,bigint,date,uuid) from public, anon, authenticated;
grant execute on function public.schools_issue_fee(uuid,uuid,text,text,bigint,date,uuid) to authenticated;

alter function public.schools_library_add_copy(uuid,uuid,text) set schema schools_private;
revoke all on function schools_private.schools_library_add_copy(uuid,uuid,text) from public, anon, authenticated;
grant execute on function schools_private.schools_library_add_copy(uuid,uuid,text) to authenticated;
create function public.schools_library_add_copy(p_school_id uuid, p_title_id uuid, p_barcode text) returns uuid language sql volatile security invoker set search_path='' as $$
select schools_private.schools_library_add_copy($1,$2,$3);
$$;
revoke all on function public.schools_library_add_copy(uuid,uuid,text) from public, anon, authenticated;
grant execute on function public.schools_library_add_copy(uuid,uuid,text) to authenticated;

alter function public.schools_library_add_title(uuid,text,text,text) set schema schools_private;
revoke all on function schools_private.schools_library_add_title(uuid,text,text,text) from public, anon, authenticated;
grant execute on function schools_private.schools_library_add_title(uuid,text,text,text) to authenticated;
create function public.schools_library_add_title(p_school_id uuid, p_title text, p_author text, p_isbn text) returns uuid language sql volatile security invoker set search_path='' as $$
select schools_private.schools_library_add_title($1,$2,$3,$4);
$$;
revoke all on function public.schools_library_add_title(uuid,text,text,text) from public, anon, authenticated;
grant execute on function public.schools_library_add_title(uuid,text,text,text) to authenticated;

alter function public.schools_library_checkout(uuid,uuid,uuid,date) set schema schools_private;
revoke all on function schools_private.schools_library_checkout(uuid,uuid,uuid,date) from public, anon, authenticated;
grant execute on function schools_private.schools_library_checkout(uuid,uuid,uuid,date) to authenticated;
create function public.schools_library_checkout(p_school_id uuid, p_copy_id uuid, p_student_id uuid, p_due_on date) returns uuid language sql volatile security invoker set search_path='' as $$
select schools_private.schools_library_checkout($1,$2,$3,$4);
$$;
revoke all on function public.schools_library_checkout(uuid,uuid,uuid,date) from public, anon, authenticated;
grant execute on function public.schools_library_checkout(uuid,uuid,uuid,date) to authenticated;

alter function public.schools_library_return(uuid,uuid) set schema schools_private;
revoke all on function schools_private.schools_library_return(uuid,uuid) from public, anon, authenticated;
grant execute on function schools_private.schools_library_return(uuid,uuid) to authenticated;
create function public.schools_library_return(p_school_id uuid, p_loan_id uuid) returns uuid language sql volatile security invoker set search_path='' as $$
select schools_private.schools_library_return($1,$2);
$$;
revoke all on function public.schools_library_return(uuid,uuid) from public, anon, authenticated;
grant execute on function public.schools_library_return(uuid,uuid) to authenticated;

alter function public.schools_list_plan_assignments(uuid) set schema schools_private;
revoke all on function schools_private.schools_list_plan_assignments(uuid) from public, anon, authenticated;
grant execute on function schools_private.schools_list_plan_assignments(uuid) to authenticated;
create function public.schools_list_plan_assignments(p_school_id uuid) returns SETOF public.school_plan_assignments language sql stable security invoker set search_path='' as $$
select * from schools_private.schools_list_plan_assignments($1);
$$;
revoke all on function public.schools_list_plan_assignments(uuid) from public, anon, authenticated;
grant execute on function public.schools_list_plan_assignments(uuid) to authenticated;

alter function public.schools_list_plans() set schema schools_private;
revoke all on function schools_private.schools_list_plans() from public, anon, authenticated;
grant execute on function schools_private.schools_list_plans() to authenticated;
create function public.schools_list_plans() returns TABLE(id uuid, name text, billing_interval text, price_minor bigint, currency text, features text[], status text, updated_at timestamp with time zone) language sql stable security invoker set search_path='' as $$
select * from schools_private.schools_list_plans();
$$;
revoke all on function public.schools_list_plans() from public, anon, authenticated;
grant execute on function public.schools_list_plans() to authenticated;

alter function public.schools_record_fee_payment(uuid,uuid,bigint,text,uuid) set schema schools_private;
revoke all on function schools_private.schools_record_fee_payment(uuid,uuid,bigint,text,uuid) from public, anon, authenticated;
grant execute on function schools_private.schools_record_fee_payment(uuid,uuid,bigint,text,uuid) to authenticated;
create function public.schools_record_fee_payment(p_school_id uuid, p_invoice_id uuid, p_amount_minor bigint, p_method text, p_request_id uuid) returns uuid language sql volatile security invoker set search_path='' as $$
select schools_private.schools_record_fee_payment($1,$2,$3,$4,$5);
$$;
revoke all on function public.schools_record_fee_payment(uuid,uuid,bigint,text,uuid) from public, anon, authenticated;
grant execute on function public.schools_record_fee_payment(uuid,uuid,bigint,text,uuid) to authenticated;

alter function public.schools_save_plan(text,text,bigint,text,text[],uuid) set schema schools_private;
revoke all on function schools_private.schools_save_plan(text,text,bigint,text,text[],uuid) from public, anon, authenticated;
grant execute on function schools_private.schools_save_plan(text,text,bigint,text,text[],uuid) to authenticated;
create function public.schools_save_plan(p_name text, p_billing_interval text, p_price_minor bigint, p_currency text, p_features text[], p_plan_id uuid DEFAULT NULL::uuid) returns uuid language sql volatile security invoker set search_path='' as $$
select schools_private.schools_save_plan($1,$2,$3,$4,$5,$6);
$$;
revoke all on function public.schools_save_plan(text,text,bigint,text,text[],uuid) from public, anon, authenticated;
grant execute on function public.schools_save_plan(text,text,bigint,text,text[],uuid) to authenticated;

alter function public.schools_set_plan_status(uuid,text) set schema schools_private;
revoke all on function schools_private.schools_set_plan_status(uuid,text) from public, anon, authenticated;
grant execute on function schools_private.schools_set_plan_status(uuid,text) to authenticated;
create function public.schools_set_plan_status(p_plan_id uuid, p_status text) returns void language sql volatile security invoker set search_path='' as $$
select schools_private.schools_set_plan_status($1,$2);
$$;
revoke all on function public.schools_set_plan_status(uuid,text) from public, anon, authenticated;
grant execute on function public.schools_set_plan_status(uuid,text) to authenticated;

alter function public.schools_transport_add_route(uuid,text,text,integer,uuid) set schema schools_private;
revoke all on function schools_private.schools_transport_add_route(uuid,text,text,integer,uuid) from public, anon, authenticated;
grant execute on function schools_private.schools_transport_add_route(uuid,text,text,integer,uuid) to authenticated;
create function public.schools_transport_add_route(p_school_id uuid, p_name text, p_vehicle_label text, p_capacity integer, p_driver_user_id uuid) returns uuid language sql volatile security invoker set search_path='' as $$
select schools_private.schools_transport_add_route($1,$2,$3,$4,$5);
$$;
revoke all on function public.schools_transport_add_route(uuid,text,text,integer,uuid) from public, anon, authenticated;
grant execute on function public.schools_transport_add_route(uuid,text,text,integer,uuid) to authenticated;

alter function public.schools_transport_add_stop(uuid,uuid,text,integer) set schema schools_private;
revoke all on function schools_private.schools_transport_add_stop(uuid,uuid,text,integer) from public, anon, authenticated;
grant execute on function schools_private.schools_transport_add_stop(uuid,uuid,text,integer) to authenticated;
create function public.schools_transport_add_stop(p_school_id uuid, p_route_id uuid, p_name text, p_stop_order integer) returns uuid language sql volatile security invoker set search_path='' as $$
select schools_private.schools_transport_add_stop($1,$2,$3,$4);
$$;
revoke all on function public.schools_transport_add_stop(uuid,uuid,text,integer) from public, anon, authenticated;
grant execute on function public.schools_transport_add_stop(uuid,uuid,text,integer) to authenticated;

alter function public.schools_transport_assign(uuid,uuid,uuid,uuid) set schema schools_private;
revoke all on function schools_private.schools_transport_assign(uuid,uuid,uuid,uuid) from public, anon, authenticated;
grant execute on function schools_private.schools_transport_assign(uuid,uuid,uuid,uuid) to authenticated;
create function public.schools_transport_assign(p_school_id uuid, p_route_id uuid, p_stop_id uuid, p_student_id uuid) returns uuid language sql volatile security invoker set search_path='' as $$
select schools_private.schools_transport_assign($1,$2,$3,$4);
$$;
revoke all on function public.schools_transport_assign(uuid,uuid,uuid,uuid) from public, anon, authenticated;
grant execute on function public.schools_transport_assign(uuid,uuid,uuid,uuid) to authenticated;

alter function public.schools_transport_unassign(uuid,uuid,uuid) set schema schools_private;
revoke all on function schools_private.schools_transport_unassign(uuid,uuid,uuid) from public, anon, authenticated;
grant execute on function schools_private.schools_transport_unassign(uuid,uuid,uuid) to authenticated;
create function public.schools_transport_unassign(p_school_id uuid, p_route_id uuid, p_student_id uuid) returns uuid language sql volatile security invoker set search_path='' as $$
select schools_private.schools_transport_unassign($1,$2,$3);
$$;
revoke all on function public.schools_transport_unassign(uuid,uuid,uuid) from public, anon, authenticated;
grant execute on function public.schools_transport_unassign(uuid,uuid,uuid) to authenticated;
