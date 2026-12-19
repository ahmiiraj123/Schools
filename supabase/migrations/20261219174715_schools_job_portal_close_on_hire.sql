begin;
-- Staged dependency: 20261219003800 verified recruitment hire must be installed
-- on the same isolated stack. There is no new remotely callable action.
create or replace function schools_private.close_recruitment_on_hire_acceptance()
returns trigger language plpgsql security definer set search_path='' as $$
declare applicant schools_private.recruitment_applications;
begin
 if old.state is distinct from 'sent' or new.state is distinct from 'accepted'
  or new.accepted_at is null or old.kind is distinct from 'staff' or new.kind is distinct from 'staff'
  or new.school_id is distinct from old.school_id or new.auth_user_id is distinct from old.auth_user_id
  or new.role is distinct from old.role or new.actor_id is distinct from old.actor_id
  or not exists(select 1 from public.schools s where s.id=new.school_id and s.status='active')
  or not exists(select 1 from public.school_memberships m where m.school_id=new.school_id
    and m.user_id=new.auth_user_id and m.role=new.role and m.active) then
  return new;
 end if;

 select a.* into applicant
 from schools_private.recruitment_hires h
 join schools_private.recruitment_applications a on a.school_id=h.school_id and a.id=h.application_id
 where h.school_id=new.school_id and h.invite_id=new.id and h.approved_by=new.actor_id
  and a.email=old.email and a.portal_intake_id is not null;
 if not found then return new;end if;

 update schools_private.recruitment_applications a set status='closed',updated_at=clock_timestamp()
 where a.school_id=applicant.school_id and a.id=applicant.id and a.status<>'closed';

 -- The domain finalizer reserves this link before issuing a tracker reference.
 -- If an interrupted submission committed the job but not its reference, still
 -- revoke the exact verified intake, without writing an invalid partial stage.
 update schools_private.application_portals p set closed_at=statement_timestamp(),
  stage=case when p.source_id is null then null else 'hired' end
 where p.id=applicant.portal_intake_id and p.school_id=applicant.school_id and p.kind='job'
  and p.contact_type='self' and p.verified_at is not null and p.closed_at is null
  and p.email=applicant.email and p.target_id=applicant.vacancy_id
  and (p.source_id is null or p.source_id=applicant.id);

 perform schools_private.log_write(new.school_id,'recruitment.hire_activated',applicant.id);
 return new;
end $$;
revoke all on function schools_private.close_recruitment_on_hire_acceptance() from public,anon,authenticated,service_role;
notify pgrst,'reload schema';
commit;
