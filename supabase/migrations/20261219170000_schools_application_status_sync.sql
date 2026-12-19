begin;
-- Applicants see only these explicitly mapped stages, never internal instructions or review notes.
create function schools_private.portal_sync_admission_record(p_school uuid,p_admission uuid,p_stage text)
returns void language plpgsql security definer set search_path='' as $$
declare v_source uuid; v_stage text;
begin
 v_stage:=case p_stage when 'applied' then 'submitted' when 'interview' then 'interview'
  when 'approved' then 'accepted' when 'rejected' then 'declined' when 'enrolled' then 'enrolled' end;
 if v_stage is null then return;end if;
 select i.reference into v_source from schools_private.verified_admission_intake i
 where i.school_id=p_school and i.admission_id=p_admission and i.completed_at is not null limit 1;
 if v_source is not null then perform schools_private.portal_sync_stage(p_school,'admission',v_source,v_stage);end if;
end $$;
revoke all on function schools_private.portal_sync_admission_record(uuid,uuid,text) from public,anon,authenticated,service_role;

create function schools_private.portal_admission_after_stage()
returns trigger language plpgsql security definer set search_path='' as $$
begin
 perform schools_private.portal_sync_admission_record(new.school_id,new.id,new.stage);
 return new;
end $$;
revoke all on function schools_private.portal_admission_after_stage() from public,anon,authenticated,service_role;
create trigger application_portal_from_admission_stage after update of stage on public.school_admissions
for each row when (old.stage is distinct from new.stage) execute function schools_private.portal_admission_after_stage();

create function schools_private.portal_origin_after_submit()
returns trigger language plpgsql security definer set search_path='' as $$
declare v_admission uuid; v_stage text;
begin
 if new.source_id is null or new.source_id is not distinct from old.source_id then return new;end if;
 if new.kind='admission' then
  select a.id,a.stage into v_admission,v_stage from schools_private.verified_admission_intake i
  join public.school_admissions a on a.school_id=i.school_id and a.id=i.admission_id
  where i.school_id=new.school_id and i.reference=new.source_id and i.completed_at is not null;
  if v_admission is not null then perform schools_private.portal_sync_admission_record(new.school_id,v_admission,v_stage);end if;
 elsif new.kind='job' then
  select a.status into v_stage from schools_private.recruitment_applications a
  where a.school_id=new.school_id and a.id=new.source_id and a.portal_intake_id=new.id;
  if v_stage is not null then perform schools_private.portal_sync_stage(new.school_id,'job',new.source_id,v_stage);end if;
 end if;
 return new;
end $$;
revoke all on function schools_private.portal_origin_after_submit() from public,anon,authenticated,service_role;
create trigger application_portal_existing_domain_stage after update of source_id on schools_private.application_portals
for each row execute function schools_private.portal_origin_after_submit();

create function schools_private.portal_job_after_stage()
returns trigger language plpgsql security definer set search_path='' as $$
begin
 if new.portal_intake_id is not null then
  perform schools_private.portal_sync_stage(new.school_id,'job',new.id,new.status);
 end if;
 return new;
end $$;
revoke all on function schools_private.portal_job_after_stage() from public,anon,authenticated,service_role;
create trigger application_portal_from_job_stage after update of status on schools_private.recruitment_applications
for each row when (old.status is distinct from new.status) execute function schools_private.portal_job_after_stage();

create or replace function public.schools_portal_session_context(p_session text,p_kind text,p_school_id uuid)
returns jsonb language sql stable security definer set search_path='' as $$
 select jsonb_build_object('email',p.email,'intake_id',p.id,'application_number',p.reference,
  'contact_type',p.contact_type,'target_id',p.target_id,'kind',p.kind,'stage',p.stage)
 from schools_private.application_portals p join schools_private.application_portal_keys k on k.portal_id=p.id
 join public.schools s on s.id=p.school_id and s.status='active'
 where length(p_session)=64 and p_session~'^[a-f0-9]{64}$' and k.digest=extensions.digest(p_session,'sha256')
 and k.purpose='session' and k.consumed_at is null and k.expires_at>statement_timestamp() and p.school_id=p_school_id
 and (p_kind is null or p.kind=p_kind) and p.verified_at is not null and p.closed_at is null
 and (p.reference is not null or p.created_at>statement_timestamp()-interval '7 days')
$$;
notify pgrst,'reload schema';
commit;
