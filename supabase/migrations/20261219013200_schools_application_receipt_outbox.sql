begin;
-- The receipt does not duplicate contact or application data. A recipient
-- must be resolved afresh on the worker side, never from client input.
create table schools_private.application_receipt_outbox(
 portal_id uuid primary key references schools_private.application_portals(id) on delete cascade,
 state text not null default 'queued' check(state in ('queued','leased','sent','failed','uncertain','cancelled')),
 attempts smallint not null default 0 check(attempts between 0 and 5),
 next_at timestamptz not null default statement_timestamp(),
 lease_id uuid, leased_until timestamptz, sent_at timestamptz,
 check((state='leased')=(lease_id is not null and leased_until is not null)),
 check((state='sent')=(sent_at is not null))
);
alter table schools_private.application_receipt_outbox enable row level security;
revoke all on schools_private.application_receipt_outbox from public,anon,authenticated,service_role;
create index application_receipt_outbox_queue on schools_private.application_receipt_outbox(next_at,portal_id) where state='queued';
create index application_receipt_outbox_expiry on schools_private.application_receipt_outbox(leased_until,portal_id) where state='leased';

-- Called only by the trusted Edge coordinator after a domain finalizer.
-- Tracking finalization and receipt intent are committed in the same RPC.
create or replace function public.schools_portal_finalize(p_school_id uuid,p_kind text,p_session text,p_source_id uuid)
returns jsonb language plpgsql security definer set search_path='' as $$
declare v_context jsonb; v_row schools_private.application_portals%rowtype; v_number text; v_already boolean; v_state text;
begin
 if p_kind is null or p_source_id is null then return null;end if;
 v_context:=public.schools_portal_session_context(p_session,p_kind,p_school_id);
 if v_context is null then return null;end if;
 select p.* into v_row from schools_private.application_portals p where p.id=(v_context->>'intake_id')::uuid and p.closed_at is null for update;
 if not found or (v_row.source_id is not null and v_row.source_id<>p_source_id) then return null;end if;
 v_already:=v_row.reference is not null;
 if not v_already then
  v_number:=case when v_row.kind='job' then 'JOB-' else 'ADM-' end||upper(encode(extensions.gen_random_bytes(8),'hex'));
  update schools_private.application_portals p set reference=v_number,source_id=p_source_id,submitted_at=statement_timestamp(),
   stage=case when v_row.kind='job' then 'received' else 'submitted' end where p.id=v_row.id returning p.* into v_row;
  insert into schools_private.application_receipt_outbox(portal_id) values(v_row.id) on conflict do nothing;
 end if;
 -- Pre-migration receipts remain untouched; no backfill or replay.
 select r.state into v_state from schools_private.application_receipt_outbox r where r.portal_id=v_row.id;
 return jsonb_build_object('applicationNumber',v_row.reference,'stage',v_row.stage,'alreadySubmitted',v_already,
  'receiptQueued',coalesce(v_state in ('queued','leased'),false),'emailSent',coalesce(v_state='sent',false));
end;
$$;

-- A lease can be retried only after an explicit known rejection. In a
-- timeout/crash we cannot assume the transport did not accept the message.
create function public.schools_claim_application_receipt(p_school_id uuid)
returns jsonb language plpgsql security definer set search_path='' as $$
declare item schools_private.application_receipt_outbox%rowtype;
begin
 update schools_private.application_receipt_outbox r
 set state='uncertain',lease_id=null,leased_until=null
 from schools_private.application_portals p
 where p.id=r.portal_id and p.school_id=p_school_id and r.state='leased'
  and r.leased_until<=statement_timestamp();
 update schools_private.application_receipt_outbox r set state='cancelled'
 from schools_private.application_portals p
 where p.id=r.portal_id and p.school_id=p_school_id and r.state='queued'
  and (p.closed_at is not null or p.submitted_at<statement_timestamp()-interval '7 days');
 with candidate as (
  select r.portal_id from schools_private.application_receipt_outbox r
  join schools_private.application_portals p on p.id=r.portal_id
  join public.schools s on s.id=p.school_id and s.status='active'
  where p.school_id=p_school_id and p.verified_at is not null and p.submitted_at is not null and p.closed_at is null
   and r.state='queued' and r.attempts<5 and r.next_at<=statement_timestamp()
  order by r.next_at,r.portal_id limit 1 for update of r skip locked
 )
 update schools_private.application_receipt_outbox r
 set state='leased',attempts=r.attempts+1,lease_id=gen_random_uuid(),
  leased_until=statement_timestamp()+interval '2 minutes'
 from candidate c where r.portal_id=c.portal_id returning r.* into item;
 if not found then return null;end if;
 return jsonb_build_object('portalId',item.portal_id,'leaseId',item.lease_id,'attempt',item.attempts);
end;
$$;

create function public.schools_finish_application_receipt(
 p_school_id uuid,p_portal_id uuid,p_lease_id uuid,p_outcome text
) returns boolean language plpgsql security definer set search_path='' as $$
begin
 if p_outcome is null or p_outcome not in ('accepted','retryable_rejection','permanent_rejection','unknown') then
  raise exception 'Unknown mail outcome' using errcode='22023';end if;
 update schools_private.application_receipt_outbox r set
  state=case when r.leased_until<=statement_timestamp() or p_outcome='unknown' then 'uncertain'
    when p_outcome='accepted' then 'sent'
    when p.closed_at is not null then 'cancelled'
    when p_outcome='retryable_rejection' and r.attempts<5 then 'queued' else 'failed' end,
  next_at=case when p_outcome='retryable_rejection'
    then statement_timestamp()+interval '1 minute'*(1 << (r.attempts-1)) else r.next_at end,
  lease_id=null,leased_until=null,
  sent_at=case when p_outcome='accepted' and r.leased_until>statement_timestamp() then statement_timestamp() end
 from schools_private.application_portals p
 where p.id=r.portal_id and p.school_id=p_school_id and r.portal_id=p_portal_id
  and r.state='leased' and r.lease_id=p_lease_id;
 return found;
end;
$$;
revoke all on function public.schools_portal_finalize(uuid,text,text,uuid),
 public.schools_claim_application_receipt(uuid),public.schools_finish_application_receipt(uuid,uuid,uuid,text)
 from public,anon,authenticated,service_role;
grant execute on function public.schools_portal_finalize(uuid,text,text,uuid),
 public.schools_claim_application_receipt(uuid),public.schools_finish_application_receipt(uuid,uuid,uuid,text) to service_role;
notify pgrst,'reload schema';
commit;
