-- Staged verified admissions. Trust only server-issued verified session context;
-- no public role may create/read drafts or submit.
create table schools_private.verified_admission_intake (
 school_id uuid not null references public.schools(id) on delete cascade,
 intake_id uuid not null,
 reference uuid not null unique default gen_random_uuid(),
 contact_email text not null,
 draft jsonb not null default '{}'::jsonb check(jsonb_typeof(draft)='object'),
 completed_at timestamptz,
 admission_id uuid,
 created_at timestamptz not null default statement_timestamp(),
 primary key(school_id,intake_id)
);
alter table schools_private.verified_admission_intake enable row level security;
revoke all on table schools_private.verified_admission_intake from public,anon,authenticated,service_role;
create index verified_admission_review_order on schools_private.verified_admission_intake
 (school_id,completed_at desc,intake_id desc) where completed_at is not null;

create function schools_private.verified_admission_email(p_email text) returns text
language plpgsql immutable set search_path='' as $$
declare v text:=lower(btrim(p_email));
begin
 if v is null or char_length(v)>254 or v!~'^[^@[:space:]]+@[^@[:space:]]+\.[^@[:space:]]+$' then
  raise exception 'Verified contact required' using errcode='42501';
 end if;
 return v;
end;
$$;
revoke all on function schools_private.verified_admission_email(text) from public,anon,authenticated,service_role;

create function public.schools_verified_admission_draft(
 p_school_id uuid,p_verified_email text,p_intake_id uuid,p_step integer default 0,p_input jsonb default '{}'::jsonb
) returns jsonb language plpgsql security definer set search_path='' as $$
declare
 v_email text:=schools_private.verified_admission_email(p_verified_email);
 v_existing schools_private.verified_admission_intake%rowtype;
 v_patch jsonb;
 v_branch uuid; v_name text; v_grade text; v_type text;
begin
 if p_school_id is null or p_intake_id is null or p_step is null or p_step not between 0 and 2
  or jsonb_typeof(p_input) is distinct from 'object' then
  raise exception 'Invalid application step' using errcode='22023';
 end if;
 if (public.schools_public_admissions_state(p_school_id)->>'open')::boolean is distinct from true then
  raise exception 'Admissions are not open' using errcode='42501';
 end if;
 if p_step=0 then
  select * into v_existing from schools_private.verified_admission_intake i
   where i.school_id=p_school_id and i.intake_id=p_intake_id and i.contact_email=v_email;
  return jsonb_build_object('draft',coalesce(v_existing.draft,'{}'::jsonb),'completed',v_existing.completed_at is not null,
   'reference',case when v_existing.completed_at is not null then v_existing.reference end);
 end if;
 if p_step=1 then
  if p_input-ARRAY['contact_name','applicant_type','eligibility_confirmed']<>'{}'::jsonb
    or jsonb_typeof(p_input->'contact_name') is distinct from 'string'
    or jsonb_typeof(p_input->'applicant_type') is distinct from 'string'
    or p_input->'eligibility_confirmed' is distinct from 'true'::jsonb then
   raise exception 'Enter valid contact details' using errcode='22023';
  end if;
  v_name:=btrim(p_input->>'contact_name');v_type:=p_input->>'applicant_type';
  if char_length(v_name) not between 2 and 100 or v_name~'[[:cntrl:]]' or v_type not in ('guardian','self') then
   raise exception 'Enter valid contact details' using errcode='22023';
  end if;
  v_patch:=jsonb_build_object('contact_name',v_name,'applicant_type',v_type,'eligibility_confirmed',true);
 else
  if p_input-ARRAY['branch_id','applicant_name','intended_grade']<>'{}'::jsonb
    or jsonb_typeof(p_input->'branch_id') is distinct from 'string'
    or jsonb_typeof(p_input->'applicant_name') is distinct from 'string'
    or jsonb_typeof(p_input->'intended_grade') is distinct from 'string'
    or (p_input->>'branch_id')!~*'^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$' then
   raise exception 'Enter valid application details' using errcode='22023';
  end if;
  v_branch:=(p_input->>'branch_id')::uuid;v_name:=btrim(p_input->>'applicant_name');v_grade:=btrim(p_input->>'intended_grade');
  if char_length(v_name) not between 2 and 100 or v_name~'[[:cntrl:]]'
    or char_length(v_grade) not between 1 and 80 or v_grade~'[[:cntrl:]]'
    or not exists(select 1 from public.school_branches b where b.school_id=p_school_id and b.id=v_branch) then
   raise exception 'Choose a branch for this school and enter the applicant name and grade' using errcode='22023';
  end if;
  v_patch:=jsonb_build_object('branch_id',v_branch,'applicant_name',v_name,'intended_grade',v_grade);
 end if;
 -- Different verified contexts cannot edit other applicants' drafts.
 if p_step=1 then
  insert into schools_private.verified_admission_intake(school_id,intake_id,contact_email)
  values(p_school_id,p_intake_id,v_email) on conflict(school_id,intake_id) do nothing;
 end if;
 select * into v_existing from schools_private.verified_admission_intake i
 where i.school_id=p_school_id and i.intake_id=p_intake_id and i.contact_email=v_email for update;
 if v_existing.intake_id is null or v_existing.completed_at is not null
   or (p_step=2 and not (v_existing.draft?'contact_name')) then
  raise exception 'Application draft unavailable' using errcode='42501';
 end if;
 update schools_private.verified_admission_intake i set draft=i.draft||v_patch
 where i.school_id=p_school_id and i.intake_id=p_intake_id
 returning i.draft into v_existing.draft;
 return jsonb_build_object('draft',v_existing.draft,'completed',false);
end;
$$;
revoke all on function public.schools_verified_admission_draft(uuid,text,uuid,integer,jsonb) from public,anon,authenticated,service_role;
grant execute on function public.schools_verified_admission_draft(uuid,text,uuid,integer,jsonb) to service_role;

create function public.schools_submit_verified_admission(
 p_school_id uuid,p_verified_email text,p_intake_id uuid,p_input jsonb
) returns jsonb language plpgsql security definer set search_path='' as $$
declare
 v_email text:=schools_private.verified_admission_email(p_verified_email);
 v_intake schools_private.verified_admission_intake%rowtype;
begin
 if p_input is distinct from '{"confirmed":true}'::jsonb then
  raise exception 'Confirm this application before submitting' using errcode='22023';
 end if;
 select * into v_intake from schools_private.verified_admission_intake i
 where i.school_id=p_school_id and i.intake_id=p_intake_id and i.contact_email=v_email for update;
 if v_intake.completed_at is not null then
  return jsonb_build_object('reference',v_intake.reference,'status','submitted');
 end if;
 if v_intake.intake_id is null or not (v_intake.draft ?& ARRAY['branch_id','applicant_name','intended_grade','contact_name','applicant_type','eligibility_confirmed']) then
  raise exception 'Complete the application first' using errcode='22023';
 end if;
 perform pg_advisory_xact_lock(hashtextextended('public_admissions:'||p_school_id::text,0));
 if (public.schools_public_admissions_state(p_school_id)->>'open')::boolean is distinct from true
   or not exists(select 1 from public.school_branches b where b.school_id=p_school_id and b.id=(v_intake.draft->>'branch_id')::uuid) then
  raise exception 'Admissions are not open for this branch' using errcode='42501';
 end if;
 update schools_private.verified_admission_intake i set completed_at=statement_timestamp()
 where i.school_id=p_school_id and i.intake_id=p_intake_id;
 return jsonb_build_object('reference',v_intake.reference,'status','submitted');
end;
$$;
revoke all on function public.schools_submit_verified_admission(uuid,text,uuid,jsonb) from public,anon,authenticated,service_role;
grant execute on function public.schools_submit_verified_admission(uuid,text,uuid,jsonb) to service_role;

create function public.schools_verified_admissions_review(
 p_school_id uuid,p_action text,p_intake_id uuid default null,p_offset integer default 0
) returns jsonb language plpgsql security definer set search_path='' as $$
declare v_intake schools_private.verified_admission_intake%rowtype; v_id uuid;
begin
 if not coalesce(schools_private.has_role(p_school_id,ARRAY['owner','administrator']::public.school_role[]),false) then
  raise exception 'Admissions review unavailable' using errcode='42501';
 end if;
 if p_action='list' then
  if p_offset is null or p_offset not between 0 and 100000 then raise exception 'Invalid page' using errcode='22023';end if;
  return (select coalesce(jsonb_agg(to_jsonb(q) order by q.completed_at desc,q.intake_id desc),'[]'::jsonb) from (
   select i.intake_id,i.reference,i.completed_at,i.admission_id,i.contact_email,
    i.draft->>'contact_name' contact_name,i.draft->>'applicant_type' applicant_type,
    i.draft->>'applicant_name' applicant_name,i.draft->>'intended_grade' intended_grade,
    b.name branch_name
   from schools_private.verified_admission_intake i
   left join public.school_branches b on b.school_id=i.school_id and b.id=(i.draft->>'branch_id')::uuid
   where i.school_id=p_school_id and i.completed_at is not null
   order by i.completed_at desc,i.intake_id desc limit 51 offset p_offset
  ) q);
 elsif p_action='promote' then
  select * into v_intake from schools_private.verified_admission_intake i
  where i.school_id=p_school_id and i.intake_id=p_intake_id and i.completed_at is not null for update;
  if v_intake.intake_id is null then raise exception 'Application unavailable' using errcode='42501';end if;
  v_id:=v_intake.admission_id;
  if v_id is null then
   v_id:=public.schools_save_admission(p_school_id,(v_intake.draft->>'branch_id')::uuid,v_intake.draft->>'applicant_name','applied',null);
   update schools_private.verified_admission_intake i set admission_id=v_id
   where i.school_id=p_school_id and i.intake_id=p_intake_id;
  end if;
  return jsonb_build_object('admission_id',v_id,'status','applied');
 end if;
 raise exception 'Invalid review action' using errcode='22023';
end;
$$;
revoke all on function public.schools_verified_admissions_review(uuid,text,uuid,integer) from public,anon,authenticated,service_role;
grant execute on function public.schools_verified_admissions_review(uuid,text,uuid,integer) to authenticated;
