begin;
create table schools_private.admission_details(
 school_id uuid not null, admission_id uuid not null, data jsonb not null default '{}'::jsonb, revision uuid not null default gen_random_uuid(),
 primary key(school_id,admission_id),
 foreign key(school_id,admission_id) references public.school_admissions(school_id,id) on delete cascade,
 check(jsonb_typeof(data)='object')
);
create table schools_private.admission_student_links(
 school_id uuid not null,admission_id uuid not null,student_id uuid not null,
 primary key(school_id,admission_id),unique(school_id,student_id),
 foreign key(school_id,admission_id) references public.school_admissions(school_id,id) on delete cascade,
 foreign key(school_id,student_id) references public.school_students(school_id,id) on delete cascade
);
alter table schools_private.admission_details enable row level security;
alter table schools_private.admission_student_links enable row level security;
revoke all on schools_private.admission_details,schools_private.admission_student_links from public,anon,authenticated,service_role;
create function schools_private.admissions_manager(t uuid) returns boolean
language sql stable set search_path='' as $$
 select schools_private.has_role(t,array['owner','administrator','principal','vice_principal']::public.school_role[]);
$$;

create function schools_private.admission_clean_details(input jsonb, allow_history boolean) returns jsonb
language plpgsql immutable set search_path='' as $$
declare k text; raw jsonb; val text; bound int; out jsonb:='{}';
begin
 if input is null or jsonb_typeof(input)<>'object' or octet_length(input::text)>6000 then
  raise exception 'Invalid admissions details' using errcode='22023';
 end if;
 for k,raw in select key,value from jsonb_each(input) loop
  if k not in ('applicant_phone','applicant_email','guardian_name','guardian_phone','guardian_email','previous_school','history_notes')
    or jsonb_typeof(raw) not in ('null','string') then raise exception 'Unsupported admissions field' using errcode='22023'; end if;
  if k in ('previous_school','history_notes') and not allow_history then raise exception 'Admissions manager required for history' using errcode='42501'; end if;
  bound:=case when k like '%_email' then 254 when k like '%_phone' then 40 when k='history_notes' then 1000 else 120 end;
  val:=nullif(btrim(raw#>>'{}'),'');
  if (k='history_notes' and replace(replace(coalesce(val,''),chr(10),''),chr(13),'')~'[[:cntrl:]]')
    or (k<>'history_notes' and coalesce(val,'')~'[[:cntrl:]]') or char_length(val)>bound
    or (k like '%_email' and val !~ '^[^@[:space:]]+@[^@[:space:]]+[.][^@[:space:]]+$')
    or (k like '%_phone' and (val !~ '^[+0-9(). -]+$' or val !~ '[0-9]')) then
   raise exception 'Invalid admissions contact or history' using errcode='22023';
  end if;
  out:=out||jsonb_build_object(k,val);
 end loop;
 return out;
end;
$$;

create function schools_private.admission_summary(t uuid,lim int,off int,filter_stage text,branch_filter uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare stage_key text:=case when filter_stage='accepted' then 'approved' else nullif(filter_stage,'') end;
begin
 perform schools_private.require_staff(t,true);
 if lim is null or lim not between 1 and 51 or off is null or off not between 0 and 100000 or
  stage_key not in ('enquiry','applied','interview','approved','rejected','enrolled') or
  (branch_filter is not null and not exists(select 1 from public.school_branches b where b.school_id=t and b.id=branch_filter)) then
  raise exception 'Invalid admissions page' using errcode='22023';
 end if;
 return coalesce((select jsonb_agg(to_jsonb(x) order by x.created_at desc,x.id) from (
  select a.id,a.branch_id,a.applicant_name,case when a.stage='approved' then 'accepted' else a.stage end as stage,a.created_at,
   l.student_id,s.student_number
  from public.school_admissions a
   left join schools_private.admission_student_links l on l.school_id=a.school_id and l.admission_id=a.id
   left join public.school_students s on s.school_id=l.school_id and s.id=l.student_id
  where a.school_id=t and (stage_key is null or a.stage=stage_key) and (branch_filter is null or a.branch_id=branch_filter)
  order by a.created_at desc,a.id limit lim offset off
 )x),'[]'::jsonb);
end;
$$;
create function schools_private.admission_detail(t uuid,aid uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare result jsonb; managing boolean;
begin
 perform schools_private.require_staff(t,true);
 managing:=schools_private.admissions_manager(t);
 select jsonb_build_object('id',a.id,'branch_id',a.branch_id,'applicant_name',a.applicant_name,
  'stage',case when a.stage='approved' then 'accepted' else a.stage end,
  'revision',md5(jsonb_build_array(a.branch_id,a.applicant_name,a.stage,d.revision)::text),
  'details',case when managing then coalesce(d.data,'{}') else coalesce(d.data,'{}')-'previous_school'-'history_notes' end,
  'student_id',l.student_id,'student_number',s.student_number,'student_has_account',s.user_id is not null,
  'student_login_email',case when schools_private.has_role(t,array['owner']::public.school_role[]) and s.user_id is null then c.contact_email else null end)
 into result from public.school_admissions a
  left join schools_private.admission_details d on d.school_id=a.school_id and d.admission_id=a.id
  left join schools_private.admission_student_links l on l.school_id=a.school_id and l.admission_id=a.id
  left join public.school_students s on s.school_id=l.school_id and s.id=l.student_id
  left join schools_private.student_contact_details c on c.school_id=l.school_id and c.student_id=l.student_id
 where a.school_id=t and a.id=aid;
 if result is null then raise exception 'Application unavailable' using errcode='P0002'; end if;
 return result;
end;
$$;

create function schools_private.save_admission_details(t uuid,b uuid,label text,requested_stage text,aid uuid,rev text,details jsonb)
returns jsonb language plpgsql security definer set search_path='' as $$
declare before public.school_admissions%rowtype; current_record jsonb; after_stage text;
 clean jsonb; prior jsonb; res uuid; managing boolean;
begin
 perform schools_private.require_staff(t,true);
 managing:=schools_private.admissions_manager(t);
 after_stage:=case when requested_stage='accepted' then 'approved' else requested_stage end;
 label:=nullif(btrim(label),'');
 if label is null or char_length(label)>100 or label~'[[:cntrl:]]' or after_stage is null or
  after_stage not in ('enquiry','applied','interview','approved','rejected') or not exists(
    select 1 from public.school_branches q where q.school_id=t and q.id=b) then
  raise exception 'Select a valid branch, applicant name and stage' using errcode='22023';
 end if;
 clean:=schools_private.admission_clean_details(details,managing);
 if aid is null then
  res:=schools_private.write_save_admission(t,b,label,after_stage,null);
 else
  select * into before from public.school_admissions a where a.school_id=t and a.id=aid for update;
  if not found then raise exception 'Application unavailable' using errcode='P0002'; end if;
  if before.stage in ('enrolled','rejected') or (before.stage='approved' and not managing)
    or (after_stage in ('approved','rejected') and not managing) then raise exception 'Application is closed or requires a manager' using errcode='42501'; end if;
  current_record:=schools_private.admission_detail(t,aid);
  if rev is distinct from current_record->>'revision' then raise exception 'Application changed; reopen it before saving' using errcode='40001'; end if;
  res:=aid;
  if (before.branch_id,before.applicant_name,before.stage) is distinct from (b,label,after_stage) then
   res:=schools_private.write_save_admission(t,b,label,after_stage,aid);
  end if;
 end if;
 if clean<>'{}' then
  select d.data into prior from schools_private.admission_details d where d.school_id=t and d.admission_id=res;
  if coalesce(prior,'{}') is distinct from (coalesce(prior,'{}')||clean) then
   insert into schools_private.admission_details as d(school_id,admission_id,data)
    values(t,res,clean) on conflict(school_id,admission_id) do update set data=d.data||excluded.data,revision=gen_random_uuid();
   perform schools_private.log_write(t,'admission.details_updated',res);
  end if;
 end if;
 return schools_private.admission_detail(t,res);
end;
$$;

create function schools_private.enrol_admission_record(t uuid,aid uuid,klass uuid,rev text,student_email_confirmed boolean)
returns jsonb language plpgsql security definer set search_path='' as $$
declare a public.school_admissions%rowtype; d jsonb; profile jsonb; e text; sid uuid;
begin
 perform schools_private.require_staff(t,false);
 select * into a from public.school_admissions q where q.school_id=t and q.id=aid for update;
 if not found then raise exception 'Application unavailable' using errcode='P0002'; end if;
 if a.stage<>'approved' or student_email_confirmed is null then raise exception 'Accepted application required' using errcode='22023'; end if;
 d:=schools_private.admission_detail(t,aid);
 if rev is distinct from d->>'revision' then raise exception 'Application changed; reopen it before enrolling' using errcode='40001'; end if;
 if not exists(select 1 from public.school_classes q where q.school_id=t and q.branch_id=a.branch_id and q.id=klass) then
  raise exception 'Select a class in the application branch' using errcode='22023';
 end if;
 if student_email_confirmed then
  e:=d#>>'{details,applicant_email}';
  if e is null or lower(e)=lower(d#>>'{details,guardian_email}') then
   raise exception 'Use the student’s own email, not the guardian address' using errcode='22023';
  end if;
 end if;
 profile:=schools_private.enrol_student(t,klass,a.applicant_name,aid);
 sid:=(profile->>'id')::uuid;
 insert into schools_private.admission_student_links values(t,aid,sid);
 if e is not null then
  perform schools_private.profile_apply_changes(t,sid,schools_private.profile_clean_changes(jsonb_build_object('contact_email',e)));
 end if;
 return schools_private.admission_detail(t,aid);
end;
$$;

create function public.schools_admissions_list(p_school_id uuid,p_limit int default 26,p_offset int default 0,p_stage text default null,p_branch_id uuid default null)
returns jsonb language sql stable security invoker set search_path='' as $$ select schools_private.admission_summary(p_school_id,p_limit,p_offset,p_stage,p_branch_id); $$;
create function public.schools_admission_details(p_school_id uuid,p_admission_id uuid)
returns jsonb language sql stable security invoker set search_path='' as $$ select schools_private.admission_detail(p_school_id,p_admission_id); $$;
create function public.schools_save_admission_details(p_school_id uuid,p_branch_id uuid,p_applicant_name text,p_stage text,p_admission_id uuid,p_revision text,p_details jsonb)
returns jsonb language sql security invoker set search_path='' as $$
 select schools_private.save_admission_details(p_school_id,p_branch_id,p_applicant_name,p_stage,p_admission_id,p_revision,p_details);
$$;
create function public.schools_enrol_admission_record(p_school_id uuid,p_admission_id uuid,p_class_id uuid,p_revision text,p_student_email_confirmed boolean)
returns jsonb language sql security invoker set search_path='' as $$
 select schools_private.enrol_admission_record(p_school_id,p_admission_id,p_class_id,p_revision,p_student_email_confirmed);
$$;
revoke all on function schools_private.admissions_manager(uuid),schools_private.admission_clean_details(jsonb,boolean) from public,anon,authenticated;
revoke all on function schools_private.admission_summary(uuid,int,int,text,uuid),schools_private.admission_detail(uuid,uuid),
 schools_private.save_admission_details(uuid,uuid,text,text,uuid,text,jsonb),schools_private.enrol_admission_record(uuid,uuid,uuid,text,boolean),
 public.schools_admissions_list(uuid,int,int,text,uuid),public.schools_admission_details(uuid,uuid),
 public.schools_save_admission_details(uuid,uuid,text,text,uuid,text,jsonb),public.schools_enrol_admission_record(uuid,uuid,uuid,text,boolean)
 from public,anon,authenticated;
grant execute on function schools_private.admission_summary(uuid,int,int,text,uuid),schools_private.admission_detail(uuid,uuid),
 schools_private.save_admission_details(uuid,uuid,text,text,uuid,text,jsonb),schools_private.enrol_admission_record(uuid,uuid,uuid,text,boolean),
 public.schools_admissions_list(uuid,int,int,text,uuid),public.schools_admission_details(uuid,uuid),
 public.schools_save_admission_details(uuid,uuid,text,text,uuid,text,jsonb),public.schools_enrol_admission_record(uuid,uuid,uuid,text,boolean)
 to authenticated;
commit;
