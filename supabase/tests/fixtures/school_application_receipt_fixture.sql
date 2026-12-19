begin;
-- Disposable test databases only. Never installed by the migrations runner.
alter table schools_private.application_receipt_outbox add column fixture_prepared_lease_id uuid;
create function public.schools_prepare_application_receipt_fixture(p_school_id uuid,p_portal_id uuid,p_lease_id uuid)
returns jsonb language plpgsql security definer set search_path='' as $$
declare v_contact text; v_kind text; v_reference text;
begin
 update schools_private.application_receipt_outbox r set fixture_prepared_lease_id=p_lease_id
 from schools_private.application_portals p join public.schools s on s.id=p.school_id
 where r.portal_id=p.id and p.school_id=p_school_id and p.id=p_portal_id
 and s.status='active' and left(s.slug,10)='synthetic-'
 and r.state='leased' and r.lease_id=p_lease_id and r.leased_until>statement_timestamp()
 and r.fixture_prepared_lease_id is distinct from p_lease_id
 and p.verified_at is not null and p.submitted_at is not null and p.closed_at is null
 and p.submitted_at>=statement_timestamp()-interval '7 days'
 and p.email~'^[a-z0-9][a-z0-9._+-]{0,60}@example\.invalid$'
 and (p.kind='admission' and p.reference~'^ADM-[0-9A-F]{16}$' or p.kind='job' and p.reference~'^JOB-[0-9A-F]{16}$')
 returning p.email,p.kind,p.reference into v_contact,v_kind,v_reference;
 if not found then return null;end if;
 return jsonb_build_object('to',v_contact,'kind',v_kind,'reference',v_reference,
  'token',schools_private.portal_new_key(p_portal_id,'link',interval '20 minutes'));
end $$;
revoke all on function public.schools_prepare_application_receipt_fixture(uuid,uuid,uuid) from public,anon,authenticated,service_role;
grant execute on function public.schools_prepare_application_receipt_fixture(uuid,uuid,uuid) to service_role;
commit;
