create table schools_private.student_contact_details (
 school_id uuid not null, student_id uuid not null, preferred_name text, contact_email text, contact_phone text,
 change_token uuid not null default gen_random_uuid(),
 primary key(school_id,student_id),
 foreign key(school_id,student_id) references public.school_students(school_id,id) on delete cascade
);
alter table schools_private.student_contact_details enable row level security;
create table schools_private.student_profile_change_requests (
 id uuid primary key default gen_random_uuid(), school_id uuid not null, student_id uuid not null,
 requested_by uuid not null, requested_at timestamptz not null default clock_timestamp(),
 base_revision text not null, base_values jsonb not null, changes jsonb not null,
 status text not null default 'pending' check(status in ('pending','approved','rejected')),
 decided_by uuid, decided_at timestamptz,
 foreign key(school_id,student_id) references public.school_students(school_id,id) on delete cascade
);
alter table schools_private.student_profile_change_requests enable row level security;
create unique index schools_student_profile_pending_one on schools_private.student_profile_change_requests(school_id,student_id) where status='pending';
create index schools_student_profile_review_queue on schools_private.student_profile_change_requests(school_id,requested_at,id) where status='pending';

create function schools_private.student_profile_staff(t uuid) returns boolean language sql stable set search_path='' as $$
 select schools_private.has_role(t,array['owner','administrator']::public.school_role[])
$$;
create function schools_private.student_profile_data(t uuid,pid uuid) returns jsonb language sql stable set search_path='' as $$
 select jsonb_build_object('school_id',s.school_id,'id',s.id,'class_id',s.class_id,'student_number',s.student_number,
   'display_name',s.display_name,'preferred_name',c.preferred_name,'contact_email',c.contact_email,'contact_phone',c.contact_phone,
   'revision',md5(jsonb_build_array(s.display_name,s.class_id,s.student_number,s.user_id,c.change_token)::text),
   'pending_request',case when r.id is null then null else jsonb_build_object('id',r.id,'status',r.status,'requested_at',r.requested_at,'changes',r.changes) end)
 from public.school_students s left join schools_private.student_contact_details c on c.school_id=s.school_id and c.student_id=s.id
 left join schools_private.student_profile_change_requests r on r.school_id=s.school_id and r.student_id=s.id and r.status='pending'
 where s.school_id=t and s.id=pid
$$;
create function schools_private.student_profile(p_school_id uuid,p_student_id uuid) returns jsonb language plpgsql stable security definer set search_path='' as $$
declare sid uuid; v jsonb;
begin
 if schools_private.student_profile_staff(p_school_id) and p_student_id is not null then sid:=p_student_id;
 elsif schools_private.has_role(p_school_id,array['student']::public.school_role[]) then
   select id into sid from public.school_students where school_id=p_school_id and user_id=auth.uid() and (p_student_id is null or id=p_student_id);
 end if;
 v:=schools_private.student_profile_data(p_school_id,sid);
 if v is null then raise exception 'Student profile not available' using errcode='42501'; end if;
 if p_student_id is null or not schools_private.student_profile_staff(p_school_id) then
   if not exists(select 1 from schools_private.student_profile_change_requests where school_id=p_school_id and student_id=sid and status='pending' and requested_by=auth.uid()) then
     v:=jsonb_set(v,'{pending_request}','null'::jsonb);
   end if;
   v:=v||jsonb_build_object('last_request',(select jsonb_build_object('id',r.id,'status',r.status,'requested_at',r.requested_at,'decided_at',r.decided_at)
     from schools_private.student_profile_change_requests r where r.school_id=p_school_id and r.student_id=sid and r.requested_by=auth.uid()
     order by r.requested_at desc,r.id limit 1));
 end if;
 return v;
end $$;

create function schools_private.profile_clean_changes(changes jsonb) returns jsonb language plpgsql immutable set search_path='' as $$
declare k text; raw jsonb; val text; out jsonb:='{}'::jsonb;
begin
 if changes is null or jsonb_typeof(changes)<>'object' or changes='{}'::jsonb then raise exception 'Enter at least one profile change' using errcode='22023'; end if;
 for k,raw in select key,value from jsonb_each(changes) loop
  if k not in ('display_name','preferred_name','contact_email','contact_phone') or jsonb_typeof(raw) not in ('string','null') then
    raise exception 'Only name and student contact fields can be changed' using errcode='22023';
  end if;
  val:=nullif(btrim(raw#>>'{}'),'');
  if (k='display_name' and val is null) or char_length(val)>(case when k='contact_email' then 254 when k='contact_phone' then 40 else 120 end)
     or val ~ '[[:cntrl:]]' or (k='contact_email' and val !~ '^[^@[:space:]]+@[^@[:space:]]+[.][^@[:space:]]+$')
     or (k='contact_phone' and val !~ '^[+0-9(). -]+$') then
    raise exception 'Invalid name or contact information' using errcode='22023';
  end if;
  out:=out||jsonb_build_object(k,val);
 end loop;
 return out;
end $$;
create function schools_private.enrol_student(p_school_id uuid,p_class_id uuid,p_display_name text,p_admission_id uuid) returns jsonb language plpgsql security definer set search_path='' as $$
declare normalized text; sid uuid; vnum text; n int; conflict_constraint text;
begin
 if p_admission_id is null then
   if not schools_private.student_profile_staff(p_school_id) then raise exception 'School administrator authorization required' using errcode='42501'; end if;
 else
   perform schools_private.require_staff(p_school_id,false);
 end if;
 normalized:=schools_private.profile_clean_changes(jsonb_build_object('display_name',p_display_name))->>'display_name';
 perform 1 from public.school_classes where school_id=p_school_id and id=p_class_id for key share;
 if not found then raise exception 'Select a class in this school' using errcode='22023'; end if;
 for n in 1..8 loop
   sid:=gen_random_uuid(); vnum:='ST-'||upper(substr(replace(sid::text,'-',''),1,10));
   if p_admission_id is not null then
     begin
       sid:=schools_private.write_enroll_student(p_school_id,p_class_id,vnum,normalized,p_admission_id);
       return schools_private.student_profile_data(p_school_id,sid);
     exception when unique_violation then
       get stacked diagnostics conflict_constraint=constraint_name;
       if conflict_constraint is distinct from 'school_students_school_id_student_number_key' then raise; end if;
       continue;
     end;
   end if;
   insert into public.school_students(school_id,id,class_id,display_name,student_number)
    values(p_school_id,sid,p_class_id,normalized,vnum)
    on conflict(school_id,student_number) do nothing;
   if found then
     perform schools_private.log_write(p_school_id,'student.enrolled',sid);
     return schools_private.student_profile_data(p_school_id,sid);
   end if;
 end loop;
 raise exception 'Could not allocate a unique student number; please retry' using errcode='23505';
end $$;
create function schools_private.profile_apply_changes(t uuid,pid uuid,c jsonb) returns void language plpgsql set search_path='' as $$
begin
 if c?'display_name' then update public.school_students set display_name=c->>'display_name' where school_id=t and id=pid; end if;
 insert into schools_private.student_contact_details as old(school_id,student_id,preferred_name,contact_email,contact_phone)
 values(t,pid,c->>'preferred_name',c->>'contact_email',c->>'contact_phone')
 on conflict(school_id,student_id) do update set
   preferred_name=case when c?'preferred_name' then excluded.preferred_name else old.preferred_name end,
   contact_email=case when c?'contact_email' then excluded.contact_email else old.contact_email end,
   contact_phone=case when c?'contact_phone' then excluded.contact_phone else old.contact_phone end,
   change_token=gen_random_uuid();
end $$;
create function schools_private.update_student_profile(p_school_id uuid,p_student_id uuid,p_revision text,p_changes jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
declare v jsonb; c jsonb;
begin
 if not schools_private.student_profile_staff(p_school_id) then raise exception 'School administrator authorization required' using errcode='42501'; end if;
 perform 1 from public.school_students where school_id=p_school_id and id=p_student_id for update;
 if not found then raise exception 'Student profile not available' using errcode='42501'; end if;
 v:=schools_private.student_profile_data(p_school_id,p_student_id);
 if p_revision is distinct from v->>'revision' then raise exception 'Student profile changed; reload before saving' using errcode='40001'; end if;
 c:=schools_private.profile_clean_changes(p_changes);
 perform schools_private.profile_apply_changes(p_school_id,p_student_id,c);
 perform schools_private.log_write(p_school_id,'student.profile.updated',p_student_id);
 return schools_private.student_profile_data(p_school_id,p_student_id);
end $$;
create function schools_private.request_student_profile_change(p_school_id uuid,p_student_id uuid,p_revision text,p_changes jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
declare v jsonb; c jsonb; base jsonb; r schools_private.student_profile_change_requests;
begin
 if not schools_private.has_role(p_school_id,array['student']::public.school_role[]) then raise exception 'Linked student authorization required' using errcode='42501'; end if;
 perform 1 from public.school_students where school_id=p_school_id and id=p_student_id and user_id=auth.uid() for update;
 if not found then raise exception 'Student profile not available' using errcode='42501'; end if;
 v:=schools_private.student_profile_data(p_school_id,p_student_id);
 if p_revision is distinct from v->>'revision' then raise exception 'Student profile changed; reload before requesting' using errcode='40001'; end if;
 if v->'pending_request'<>'null'::jsonb then raise exception 'There is already a pending request for this student' using errcode='22023'; end if;
 c:=schools_private.profile_clean_changes(p_changes);
 select coalesce(jsonb_object_agg(k,value),'{}'::jsonb),coalesce(jsonb_object_agg(k,v->k),'{}'::jsonb)
 into c,base from jsonb_each(c) as d(k,value) where value is distinct from v->k;
 if c='{}'::jsonb then raise exception 'No profile details have changed' using errcode='22023'; end if;
 insert into schools_private.student_profile_change_requests(school_id,student_id,requested_by,base_revision,base_values,changes)
 values(p_school_id,p_student_id,auth.uid(),p_revision,base,c) returning * into r;
 perform schools_private.log_write(p_school_id,'student.profile.requested',r.id);
 return jsonb_build_object('id',r.id,'status',r.status,'requested_at',r.requested_at,'changes',r.changes);
end $$;
create function schools_private.student_profile_requests(p_school_id uuid,p_limit integer,p_offset integer) returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
 if not schools_private.student_profile_staff(p_school_id) then raise exception 'School administrator authorization required' using errcode='42501'; end if;
 if coalesce(p_limit,0) not between 1 and 50 or coalesce(p_offset,-1) not between 0 and 1000000 then raise exception 'Invalid request page' using errcode='22023'; end if;
 return (select coalesce(jsonb_agg(to_jsonb(q) order by q.requested_at,q.id),'[]') from (
  select r.id,r.student_id,s.student_number,s.display_name,r.requested_at,r.status,r.base_values,r.changes
  from schools_private.student_profile_change_requests r join public.school_students s on s.school_id=r.school_id and s.id=r.student_id
  where r.school_id=p_school_id and r.status='pending' order by r.requested_at,r.id limit p_limit offset p_offset
 ) q);
end $$;
create function schools_private.review_student_profile_change(p_school_id uuid,p_request_id uuid,p_decision text) returns jsonb language plpgsql security definer set search_path='' as $$
declare r schools_private.student_profile_change_requests; v jsonb; linked uuid;
begin
 if not schools_private.student_profile_staff(p_school_id) then raise exception 'School administrator authorization required' using errcode='42501'; end if;
 if p_decision is null or p_decision not in ('approve','reject') then raise exception 'Select approve or reject' using errcode='22023'; end if;
 select * into r from schools_private.student_profile_change_requests where school_id=p_school_id and id=p_request_id;
 if not found then raise exception 'Profile change request not available' using errcode='42501'; end if;
 select user_id into linked from public.school_students where school_id=p_school_id and id=r.student_id for update;
 select * into r from schools_private.student_profile_change_requests where school_id=p_school_id and id=p_request_id and status='pending' for update;
 if not found then raise exception 'Profile change request is no longer pending' using errcode='22023'; end if;
 if p_decision='approve' then
   v:=schools_private.student_profile_data(p_school_id,r.student_id);
   if auth.uid()=r.requested_by then raise exception 'Ask another school administrator to review your request' using errcode='42501'; end if;
   if linked is distinct from r.requested_by or r.base_revision is distinct from v->>'revision' then
     raise exception 'Student profile changed since this request; reject it and ask the student to submit again' using errcode='40001';
   end if;
   perform schools_private.profile_apply_changes(p_school_id,r.student_id,r.changes);
 end if;
 update schools_private.student_profile_change_requests set status=case p_decision when 'approve' then 'approved' else 'rejected' end,
  decided_by=auth.uid(),decided_at=clock_timestamp() where id=r.id returning * into r;
 perform schools_private.log_write(p_school_id,'student.profile.'||r.status,r.id);
 return jsonb_build_object('id',r.id,'student_id',r.student_id,'status',r.status);
end $$;
create function public.schools_enrol_student(p_school_id uuid,p_class_id uuid,p_display_name text,p_admission_id uuid default null) returns jsonb language sql security invoker set search_path='' as $$ select schools_private.enrol_student(p_school_id,p_class_id,p_display_name,p_admission_id) $$;
revoke all on function public.schools_enrol_student(uuid,uuid,text,uuid),schools_private.enrol_student(uuid,uuid,text,uuid) from public,anon,authenticated;
grant execute on function public.schools_enrol_student(uuid,uuid,text,uuid),schools_private.enrol_student(uuid,uuid,text,uuid) to authenticated;
create function public.schools_student_profile(p_school_id uuid,p_student_id uuid default null) returns jsonb language sql stable security invoker set search_path='' as $$ select schools_private.student_profile(p_school_id,p_student_id) $$;
revoke all on function public.schools_student_profile(uuid,uuid),schools_private.student_profile(uuid,uuid) from public,anon,authenticated;
grant execute on function public.schools_student_profile(uuid,uuid),schools_private.student_profile(uuid,uuid) to authenticated;
create function public.schools_update_student_profile(p_school_id uuid,p_student_id uuid,p_revision text,p_changes jsonb) returns jsonb language sql security invoker set search_path='' as $$ select schools_private.update_student_profile(p_school_id,p_student_id,p_revision,p_changes) $$;
revoke all on function public.schools_update_student_profile(uuid,uuid,text,jsonb),schools_private.update_student_profile(uuid,uuid,text,jsonb) from public,anon,authenticated;
grant execute on function public.schools_update_student_profile(uuid,uuid,text,jsonb),schools_private.update_student_profile(uuid,uuid,text,jsonb) to authenticated;
create function public.schools_request_student_profile_change(p_school_id uuid,p_student_id uuid,p_revision text,p_changes jsonb) returns jsonb language sql security invoker set search_path='' as $$ select schools_private.request_student_profile_change(p_school_id,p_student_id,p_revision,p_changes) $$;
revoke all on function public.schools_request_student_profile_change(uuid,uuid,text,jsonb),schools_private.request_student_profile_change(uuid,uuid,text,jsonb) from public,anon,authenticated;
grant execute on function public.schools_request_student_profile_change(uuid,uuid,text,jsonb),schools_private.request_student_profile_change(uuid,uuid,text,jsonb) to authenticated;
create function public.schools_student_profile_requests(p_school_id uuid,p_limit integer default 25,p_offset integer default 0) returns jsonb language sql stable security invoker set search_path='' as $$ select schools_private.student_profile_requests(p_school_id,p_limit,p_offset) $$;
revoke all on function public.schools_student_profile_requests(uuid,integer,integer),schools_private.student_profile_requests(uuid,integer,integer) from public,anon,authenticated;
grant execute on function public.schools_student_profile_requests(uuid,integer,integer),schools_private.student_profile_requests(uuid,integer,integer) to authenticated;
create function public.schools_review_student_profile_change(p_school_id uuid,p_request_id uuid,p_decision text) returns jsonb language sql security invoker set search_path='' as $$ select schools_private.review_student_profile_change(p_school_id,p_request_id,p_decision) $$;
revoke all on function public.schools_review_student_profile_change(uuid,uuid,text),schools_private.review_student_profile_change(uuid,uuid,text) from public,anon,authenticated;
grant execute on function public.schools_review_student_profile_change(uuid,uuid,text),schools_private.review_student_profile_change(uuid,uuid,text) to authenticated;
revoke all on function schools_private.student_profile_staff(uuid),schools_private.student_profile_data(uuid,uuid),schools_private.profile_clean_changes(jsonb),schools_private.profile_apply_changes(uuid,uuid,jsonb) from public,anon,authenticated;

