begin;
-- Both reads are restricted to the authenticated guardian's verified link
-- in the active school. No broader RLS policy is introduced.
create or replace function public.schools_parent_fee_overview(
 p_school_id uuid,p_student_id uuid default null,p_offset integer default 0
) returns jsonb language plpgsql stable security definer set search_path='' as $$
declare
 v_user uuid:=auth.uid();
 v_totals jsonb;
 v_bills jsonb;
 v_more boolean;
begin
 if v_user is null or not coalesce(schools_private.has_role(p_school_id,array['parent']::public.school_role[]),false) then
  raise exception 'Parent fees unavailable' using errcode='42501';
 end if;
 if p_offset is null or p_offset<0 or p_offset>10080 or p_offset%12<>0 then
  raise exception 'Invalid fees page' using errcode='22023';
 end if;
 if p_student_id is null then
  return jsonb_build_object('children',coalesce((
   select jsonb_agg(jsonb_build_object('student_id',s.id,'display_name',s.display_name) order by lower(s.display_name),s.id)
   from schools_private.guardians g join public.school_students s
    on s.school_id=g.school_id and s.id=g.student_id
   where g.school_id=p_school_id and g.guardian_user_id=v_user and g.verified_at<=statement_timestamp()
  ),'[]'::jsonb),'totals','[]'::jsonb,'bills','[]'::jsonb,'has_more',false);
 end if;
 if not exists(select 1 from schools_private.guardians g join public.school_students s
   on s.school_id=g.school_id and s.id=g.student_id
   where g.school_id=p_school_id and g.student_id=p_student_id and g.guardian_user_id=v_user and g.verified_at<=statement_timestamp())
   or not coalesce(schools_private.can_read_fee(p_school_id,p_student_id),false) then
  raise exception 'Parent fees unavailable' using errcode='42501';
 end if;
 -- Total Due covers all outstanding bills, not only this page or monthly tuition.
 select coalesce(jsonb_agg(to_jsonb(x) order by x.currency,x.minor_digits),'[]'::jsonb) into v_totals
 from (select b.currency,b.minor_digits,sum(greatest(b.outstanding_minor,0))::text outstanding_minor
   from public.school_fee_balances b where b.school_id=p_school_id and b.student_id=p_student_id
   group by b.currency,b.minor_digits) x;
 with page as (
  select b.id,b.billing_month,b.label,b.due_date,b.currency,b.minor_digits,b.amount_minor,b.paid_minor,b.outstanding_minor
  from public.school_fee_balances b
  where b.school_id=p_school_id and b.student_id=p_student_id and b.billing_month is not null
  order by b.billing_month desc,b.id limit 13 offset p_offset
 ), visible as (select * from page order by billing_month desc,id limit 12)
 select coalesce((select jsonb_agg(to_jsonb(v) order by v.billing_month desc,v.id) from visible v),'[]'::jsonb),
  (select count(*)>12 from page)
 into v_bills,v_more;
 return jsonb_build_object('children','[]'::jsonb,'totals',v_totals,'bills',v_bills,'has_more',v_more and p_offset<10080);
end;
$$;
revoke all on function public.schools_parent_fee_overview(uuid,uuid,integer) from public,anon,authenticated,service_role;
grant execute on function public.schools_parent_fee_overview(uuid,uuid,integer) to authenticated;
-- No payment write. The existing document helper may initialize the standard
-- invoice bank reference idempotently; it never records collection.
create function public.schools_parent_fee_document(
 p_school_id uuid,p_student_id uuid,p_invoice_id uuid
) returns jsonb language plpgsql security definer set search_path='' as $$
declare actor uuid:=auth.uid();
begin
 if actor is null or not coalesce(schools_private.has_role(p_school_id,array['parent']::public.school_role[]),false) then
  raise exception 'Invoice unavailable' using errcode='42501';
 end if;
 perform 1 from public.school_memberships m where m.school_id=p_school_id and m.user_id=actor and m.role='parent' and m.active for share;
 if not found then raise exception 'Invoice unavailable' using errcode='42501';end if;
 perform 1 from schools_private.guardians g
 join public.school_students s on s.school_id=g.school_id and s.id=g.student_id
 where g.school_id=p_school_id and g.student_id=p_student_id and g.guardian_user_id=actor
 and g.verified_at<=statement_timestamp() for share of g,s;
 if not found then raise exception 'Invoice unavailable' using errcode='42501';end if;
 perform 1 from public.school_fee_invoices i where i.school_id=p_school_id and i.student_id=p_student_id
 and i.id=p_invoice_id and i.billing_month is not null for share;
 if not found then raise exception 'Invoice unavailable' using errcode='42501';end if;
 return schools_private.fee_invoice_document(p_school_id,p_invoice_id)||jsonb_build_object('student_id',p_student_id);
end;
$$;
revoke all on function public.schools_parent_fee_document(uuid,uuid,uuid) from public,anon,authenticated,service_role;
grant execute on function public.schools_parent_fee_document(uuid,uuid,uuid) to authenticated;
notify pgrst,'reload schema';
commit;
