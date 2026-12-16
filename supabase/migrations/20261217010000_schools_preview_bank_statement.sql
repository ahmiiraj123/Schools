-- Read-only preview: only references leave the browser, and no payment is written.
create function schools_private.preview_bank_statement(p_school uuid,p_references text[])
returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
 if (select auth.jwt()->>'aal') is distinct from 'aal2'
 or not coalesce(schools_private.has_role(p_school,array['owner']::public.school_role[]),false)
 or not exists(select from public.schools where id=p_school and status='active') then
  raise exception 'Verified school owner access required' using errcode='42501';
 end if;
 if p_references is null or cardinality(p_references)>100 or exists(
  select from unnest(p_references) r where r is null or r !~ '^SCH[0-9]{15}$'
 ) then raise exception 'Invalid statement references' using errcode='22023';end if;
 return (select coalesce(jsonb_agg(jsonb_build_object(
   'reference',r.reference,'currency',i.currency,'minor_digits',i.minor_digits,'outstanding_minor',i.outstanding_minor
 ) order by r.reference),'[]')
 from schools_private.fee_bank_references r join public.school_fee_balances i on i.school_id=r.school_id and i.id=r.invoice_id
 where r.school_id=p_school and r.reference=any(p_references));
end $$;
revoke all on function schools_private.preview_bank_statement(uuid,text[]) from public,anon,authenticated,service_role;
grant execute on function schools_private.preview_bank_statement(uuid,text[]) to authenticated;
create function public.schools_preview_bank_statement(p_school_id uuid,p_references text[])
returns jsonb language sql stable set search_path='' as $$
 select schools_private.preview_bank_statement(p_school_id,p_references)
$$;
revoke all on function public.schools_preview_bank_statement(uuid,text[]) from public,anon,authenticated,service_role;
grant execute on function public.schools_preview_bank_statement(uuid,text[]) to authenticated;
