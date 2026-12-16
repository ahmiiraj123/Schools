begin;

-- NULL remains valid for historical applications only. New rows must select a class.
create unique index school_classes_admission_branch_identity on public.school_classes(school_id,branch_id,id);
alter table public.school_admissions add column intended_class_id uuid,
 add constraint school_admissions_intended_class_scope foreign key(school_id,branch_id,intended_class_id)
 references public.school_classes(school_id,branch_id,id) deferrable initially immediate;

create function schools_private.require_new_admission_class() returns trigger
language plpgsql set search_path='' as $$
begin
 if new.intended_class_id is null then raise exception 'Select an intended class in the application branch' using errcode='22023'; end if;
 return new;
end;
$$;
revoke all on function schools_private.require_new_admission_class() from public,anon,authenticated;
create trigger school_admissions_require_class before insert on public.school_admissions
 for each row execute function schools_private.require_new_admission_class();

create or replace function schools_private.admission_clean_details(input jsonb, allow_history boolean) returns jsonb
language plpgsql immutable set search_path='' as $$
declare k text; raw jsonb; val text; bound int; start_year int; out jsonb:='{}';
begin
 if input is null or jsonb_typeof(input)<>'object' or octet_length(input::text)>7500 then
  raise exception 'Invalid admissions details' using errcode='22023';
 end if;
 for k,raw in select key,value from jsonb_each(input) loop
  if k not in ('applicant_phone','applicant_email','guardian_name','guardian_phone','guardian_email','previous_school','history_notes','previous_grade','previous_academic_year','previous_result_summary')
    or jsonb_typeof(raw) not in ('null','string') then raise exception 'Unsupported admissions field' using errcode='22023'; end if;
  if k in ('previous_school','history_notes','previous_grade','previous_academic_year','previous_result_summary') and not allow_history then raise exception 'Admissions manager required for history' using errcode='42501'; end if;
  bound:=case when k like '%_email' then 254 when k like '%_phone' then 40 when k='history_notes' then 1000 when k='previous_result_summary' then 400 when k='previous_grade' then 40 when k='previous_academic_year' then 9 else 120 end;
  val:=nullif(btrim(raw#>>'{}'),'');
  if (k in ('history_notes','previous_result_summary') and replace(replace(coalesce(val,''),chr(10),''),chr(13),'')~'[[:cntrl:]]')
    or (k not in ('history_notes','previous_result_summary') and coalesce(val,'')~'[[:cntrl:]]') or char_length(val)>bound
    or (k like '%_email' and val !~ '^[^@[:space:]]+@[^@[:space:]]+[.][^@[:space:]]+$')
    or (k like '%_phone' and (val !~ '^[+0-9(). -]+$' or val !~ '[0-9]')) then
   raise exception 'Invalid admissions contact or history' using errcode='22023';
  end if;
  if k='previous_academic_year' and val is not null then
   if val !~ '^(19|20)[0-9]{2}([/-]([0-9]{2}|[0-9]{4}))?$' then
    raise exception 'Use a school year such as 2025 or 2025/26' using errcode='22023';
   end if;
   start_year:=left(val,4)::int;
   if (length(val)=7 and right(val,2)::int<>mod(start_year+1,100))
      or (length(val)=9 and right(val,4)::int<>start_year+1) then
    raise exception 'The academic year must end in the following year' using errcode='22023';
   end if;
  end if;
  out:=out||jsonb_build_object(k,val);
 end loop;
 return out;
end;
$$;

drop function public.schools_admissions_list(uuid,int,int,text,uuid);
drop function schools_private.admission_summary(uuid,int,int,text,uuid);
create function schools_private.admission_summary(t uuid,lim int,off int,filter_stage text,branch_filter uuid,status_filter text)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare stage_key text:=case when filter_stage='accepted' then 'approved' else nullif(filter_stage,'') end;
 category text:=coalesce(nullif(status_filter,''),'all');
begin
 perform schools_private.require_staff(t,true);
 if lim is null or lim not between 1 and 51 or off is null or off not between 0 and 100000 or
  category not in ('all','pending','accepted','rejected') or stage_key not in ('enquiry','applied','interview','approved','rejected','enrolled') or
  (branch_filter is not null and not exists(select 1 from public.school_branches b where b.school_id=t and b.id=branch_filter)) then
  raise exception 'Invalid admissions page' using errcode='22023';
 end if;
 return coalesce((select jsonb_agg(to_jsonb(x) order by x.created_at desc,x.id) from (
  select a.id,a.branch_id,a.applicant_name,case when a.stage='approved' then 'accepted' else a.stage end as stage,a.created_at,
   a.intended_class_id,c.name as intended_class_name,l.student_id,s.student_number
  from public.school_admissions a
   left join public.school_classes c on c.school_id=a.school_id and c.branch_id=a.branch_id and c.id=a.intended_class_id
   left join schools_private.admission_student_links l on l.school_id=a.school_id and l.admission_id=a.id
   left join public.school_students s on s.school_id=l.school_id and s.id=l.student_id
  where a.school_id=t and (stage_key is null or a.stage=stage_key) and (branch_filter is null or a.branch_id=branch_filter)
    and (category='all' or (category='pending' and a.stage in ('enquiry','applied','interview'))
      or (category='accepted' and a.stage in ('approved','enrolled')) or (category='rejected' and a.stage='rejected'))
  order by a.created_at desc,a.id limit lim offset off
 )x),'[]'::jsonb);
end;
$$;
create function public.schools_admissions_list(
 p_school_id uuid,p_limit int default 26,p_offset int default 0,p_stage text default null,p_branch_id uuid default null,p_status text default null)
returns jsonb language sql stable security invoker set search_path='' as $$
 select schools_private.admission_summary(p_school_id,p_limit,p_offset,p_stage,p_branch_id,p_status);
$$;
revoke all on function public.schools_admissions_list(uuid,int,int,text,uuid,text),
 schools_private.admission_summary(uuid,int,int,text,uuid,text) from public,anon,authenticated;
grant execute on function public.schools_admissions_list(uuid,int,int,text,uuid,text),
 schools_private.admission_summary(uuid,int,int,text,uuid,text) to authenticated;

create or replace function schools_private.admission_detail(t uuid,aid uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare result jsonb; managing boolean;
begin
 perform schools_private.require_staff(t,true);
 managing:=schools_private.admissions_manager(t);
 select jsonb_build_object('id',a.id,'branch_id',a.branch_id,'applicant_name',a.applicant_name,
  'stage',case when a.stage='approved' then 'accepted' else a.stage end,
  'intended_class_id',a.intended_class_id,'intended_class_name',c0.name,
  'revision',md5(jsonb_build_array(a.branch_id,a.applicant_name,a.stage,a.intended_class_id,d.revision)::text),
  'details',case when managing then coalesce(d.data,'{}') else coalesce(d.data,'{}')-array['previous_school','history_notes','previous_grade','previous_academic_year','previous_result_summary'] end,
  'student_id',l.student_id,'student_number',s.student_number,'student_has_account',s.user_id is not null,
  'student_login_email',case when schools_private.has_role(t,array['owner']::public.school_role[]) and s.user_id is null then c.contact_email else null end)
 into result from public.school_admissions a
  left join schools_private.admission_details d on d.school_id=a.school_id and d.admission_id=a.id
  left join public.school_classes c0 on c0.school_id=a.school_id and c0.branch_id=a.branch_id and c0.id=a.intended_class_id
  left join schools_private.admission_student_links l on l.school_id=a.school_id and l.admission_id=a.id
  left join public.school_students s on s.school_id=l.school_id and s.id=l.student_id
  left join schools_private.student_contact_details c on c.school_id=l.school_id and c.student_id=l.student_id
 where a.school_id=t and a.id=aid;
 if result is null then raise exception 'Application unavailable' using errcode='P0002'; end if;
 return result;
end;
$$;
create or replace function schools_private.save_admission_details(t uuid,b uuid,label text,requested_stage text,aid uuid,rev text,details jsonb)
returns jsonb language plpgsql security definer set search_path='' as $$
declare before public.school_admissions%rowtype; current_record jsonb; after_stage text;
 clean jsonb; prior jsonb; res uuid; managing boolean; chosen uuid; change_branch boolean:=false;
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
 if jsonb_typeof(details->'intended_class_id')='string' then
  if details->>'intended_class_id' !~* '^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$' then
   raise exception 'Select an intended class in the application branch' using errcode='22023';
  end if;
  chosen:=(details->>'intended_class_id')::uuid;
 elsif details?'intended_class_id' and jsonb_typeof(details->'intended_class_id')<>'null' then
  raise exception 'Select an intended class in the application branch' using errcode='22023';
 end if;
 clean:=schools_private.admission_clean_details(details-'intended_class_id',managing);
 if aid is null then
  if after_stage not in ('enquiry','applied') then raise exception 'Start with an enquiry or application' using errcode='22023'; end if;
  perform 1 from public.school_classes q where q.school_id=t and q.branch_id=b and q.id=chosen for key share;
  if not found then raise exception 'Select an intended class in the application branch' using errcode='22023'; end if;
  insert into public.school_admissions(school_id,branch_id,applicant_name,stage,intended_class_id)
   values(t,b,label,after_stage,chosen) returning id into res;
  perform schools_private.log_write(t,'admission.'||after_stage,res);
 else
  select * into before from public.school_admissions a where a.school_id=t and a.id=aid for update;
  if not found then raise exception 'Application unavailable' using errcode='P0002'; end if;
  if before.stage in ('enrolled','rejected') or (before.stage='approved' and not managing)
    or (after_stage in ('approved','rejected') and not managing) then raise exception 'Application is closed or requires a manager' using errcode='42501'; end if;
  current_record:=schools_private.admission_detail(t,aid);
  if rev is distinct from current_record->>'revision' then raise exception 'Application changed; reopen it before saving' using errcode='40001'; end if;
  if chosen is null then chosen:=before.intended_class_id; end if;
  if chosen is not null then
   perform 1 from public.school_classes q where q.school_id=t and q.branch_id=b and q.id=chosen for key share;
   if not found then raise exception 'Select an intended class in the application branch' using errcode='22023'; end if;
  end if;
  res:=aid;
  change_branch:=before.intended_class_id is not null and before.branch_id<>b;
  if change_branch then set constraints public.school_admissions_intended_class_scope deferred; end if;
  if (before.branch_id,before.applicant_name,before.stage) is distinct from (b,label,after_stage) then
   res:=schools_private.write_save_admission(t,b,label,after_stage,aid);
  end if;
  if chosen is distinct from before.intended_class_id then
   update public.school_admissions q set intended_class_id=chosen where q.school_id=t and q.id=aid;
   perform schools_private.log_write(t,'admission.intended_class_updated',res);
  end if;
  if change_branch then set constraints public.school_admissions_intended_class_scope immediate; end if;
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
create or replace function schools_private.write_enroll_student(p_school_id uuid,p_class_id uuid,p_student_number text,p_display_name text,p_admission_id uuid default null)
returns uuid language plpgsql security definer set search_path='' as $$
declare t uuid; b uuid;
begin
 perform schools_private.require_staff(p_school_id,false);
 select branch_id into b from public.school_classes where school_id=p_school_id and id=p_class_id for key share;
 if not found then raise exception 'Class not available'; end if;
 if p_admission_id is not null then
  update public.school_admissions set stage='enrolled' where school_id=p_school_id and id=p_admission_id and stage='approved' and branch_id=b
   and (intended_class_id is null or intended_class_id=p_class_id);
  if not found then raise exception 'Accepted application in its intended class and branch required' using errcode='22023'; end if;
  perform schools_private.log_write(p_school_id,'admission.enrolled',p_admission_id);
 end if;
 insert into public.school_students(school_id,class_id,student_number,display_name)
  values(p_school_id,p_class_id,trim(p_student_number),trim(p_display_name)) returning id into t;
 perform schools_private.log_write(p_school_id,'student.enroll',t);
 return t;
end;
$$;
create or replace function schools_private.enrol_admission_record(t uuid,aid uuid,klass uuid,rev text,student_email_confirmed boolean)
returns jsonb language plpgsql security definer set search_path='' as $$
declare a public.school_admissions%rowtype; d jsonb; profile jsonb; e text; sid uuid; selected_class uuid;
begin
 perform schools_private.require_staff(t,false);
 select * into a from public.school_admissions q where q.school_id=t and q.id=aid for update;
 if not found then raise exception 'Application unavailable' using errcode='P0002'; end if;
 if a.stage<>'approved' or student_email_confirmed is null then raise exception 'Accepted application required' using errcode='22023'; end if;
 d:=schools_private.admission_detail(t,aid);
 if rev is distinct from d->>'revision' then raise exception 'Application changed; reopen it before enrolling' using errcode='40001'; end if;
 selected_class:=coalesce(klass,a.intended_class_id);
 if a.intended_class_id is not null and selected_class is distinct from a.intended_class_id then
  raise exception 'Enrol in the intended class, or update the application first' using errcode='22023';
 end if;
 if not exists(select 1 from public.school_classes q where q.school_id=t and q.branch_id=a.branch_id and q.id=selected_class) then
  raise exception 'Select a class in the application branch' using errcode='22023';
 end if;
 if student_email_confirmed then
  e:=d#>>'{details,applicant_email}';
  if e is null or lower(e)=lower(d#>>'{details,guardian_email}') then
   raise exception 'Use the student’s own email, not the guardian address' using errcode='22023';
  end if;
 end if;
 profile:=schools_private.enrol_student(t,selected_class,a.applicant_name,aid);
 sid:=(profile->>'id')::uuid;
 insert into schools_private.admission_student_links values(t,aid,sid);
 if e is not null then
  perform schools_private.profile_apply_changes(t,sid,schools_private.profile_clean_changes(jsonb_build_object('contact_email',e)));
 end if;
 return schools_private.admission_detail(t,aid);
end;
$$;

create or replace function public.schools_enrol_admission_record(
 p_school_id uuid,p_admission_id uuid,p_class_id uuid default null,p_revision text default null,p_student_email_confirmed boolean default false)
returns jsonb language sql security invoker set search_path='' as $$
 select schools_private.enrol_admission_record(p_school_id,p_admission_id,p_class_id,p_revision,p_student_email_confirmed);
$$;

commit;
