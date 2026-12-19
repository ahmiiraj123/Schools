begin;
create function schools_private.portal_sync_admission_update()
returns trigger language plpgsql security definer set search_path='' as $$
declare v_source uuid; v_stage text;
begin
 if old.stage is not distinct from new.stage then return new;end if;
 select i.reference into v_source from schools_private.verified_admission_intake i
  where i.school_id=new.school_id and i.admission_id=new.id and i.completed_at is not null;
 v_stage:=case new.stage when 'applied' then 'submitted' when 'interview' then 'interview'
   when 'approved' then 'accepted' when 'rejected' then 'declined' when 'enrolled' then 'enrolled' end;
 if v_source is not null and v_stage is not null then
  perform schools_private.portal_sync_stage(new.school_id,'admission',v_source,v_stage);
 end if;
 return new;
end;
$$;
create function schools_private.portal_sync_recruitment_update()
returns trigger language plpgsql security definer set search_path='' as $$
begin
 if new.portal_intake_id is not null and old.status is distinct from new.status then
  perform schools_private.portal_sync_stage(new.school_id,'job',new.id,new.status::text);
 end if;
 return new;
end;
$$;
revoke all on function schools_private.portal_sync_admission_update(),schools_private.portal_sync_recruitment_update()
 from public,anon,authenticated,service_role;
create trigger application_portal_admission_update after update of stage on public.school_admissions
 for each row execute function schools_private.portal_sync_admission_update();
create trigger application_portal_recruitment_update after update of status on schools_private.recruitment_applications
 for each row execute function schools_private.portal_sync_recruitment_update();
commit;
