begin;

create table schools_private.student_access_requests(
 request_id uuid primary key default gen_random_uuid(), school_id uuid not null, student_id uuid not null,
 requester_id uuid not null references auth.users(id) on delete cascade,
 status text not null default 'pending' check(status in ('pending','approved','declined','superseded')),
 requested_at timestamptz not null default clock_timestamp(),
 decided_at timestamptz, decided_by uuid references auth.users(id) on delete set null,
 foreign key(school_id,student_id) references public.school_students(school_id,id) on delete cascade
);
create unique index student_access_one_pending on schools_private.student_access_requests(school_id,student_id) where status='pending';
create index student_access_request_history on schools_private.student_access_requests(school_id,student_id,requester_id,requested_at desc);
alter table schools_private.student_access_requests enable row level security;
revoke all on table schools_private.student_access_requests from public,anon,authenticated;

create function schools_private.invalidate_student_access_request()
returns trigger language plpgsql security definer set search_path='' as $$
begin
 if tg_table_name='school_students' then
  update schools_private.student_access_requests r set status='superseded',decided_at=clock_timestamp()
   where r.school_id=old.school_id and r.student_id=old.id and r.status='pending';
 elsif old.role='student' and (tg_op='DELETE' or new.active) then
  update schools_private.student_access_requests r set status='superseded',decided_at=clock_timestamp()
   where r.school_id=old.school_id and r.requester_id=old.user_id and r.status='pending';
 end if;
 return null;
end $$;
revoke all on function schools_private.invalidate_student_access_request() from public,anon,authenticated;
create trigger student_access_request_link_changed after update of user_id on public.school_students
 for each row when (old.user_id is distinct from new.user_id) execute function schools_private.invalidate_student_access_request();
create trigger student_access_request_activated after update of active on public.school_memberships
 for each row when (old.active is distinct from new.active and new.active and new.role='student') execute function schools_private.invalidate_student_access_request();
create trigger student_access_request_role_removed after delete on public.school_memberships
 for each row when (old.role='student') execute function schools_private.invalidate_student_access_request();

create function schools_private.my_student_access_requests(p_school_id uuid,p_submit boolean)
returns jsonb language plpgsql security definer set search_path='' as $$
declare caller uuid:=auth.uid(); pupil uuid; role_is_active boolean;
begin
 if caller is null then raise exception 'Sign in required' using errcode='42501';end if;
 if coalesce(p_submit,false) then
  if p_school_id is null then raise exception 'Select the school to request access' using errcode='22023';end if;
  select s.id into pupil from public.school_students s join public.schools sc on sc.id=s.school_id and sc.status='active'
   where s.school_id=p_school_id and s.user_id=caller for update of s;
  if not found then raise exception 'Student access request unavailable' using errcode='42501';end if;
  select m.active into role_is_active from public.school_memberships m
   where m.school_id=p_school_id and m.user_id=caller and m.role='student' for update;
  if role_is_active is distinct from false then raise exception 'Student access request unavailable' using errcode='42501';end if;
  insert into schools_private.student_access_requests(school_id,student_id,requester_id) values(p_school_id,pupil,caller)
   on conflict (school_id,student_id) where status='pending' do nothing;
  if found then
   insert into schools_private.audit_log(school_id,actor_id,action,target_id,subject_user_id)
    values(p_school_id,caller,'student_login.access_requested',pupil,caller);
  end if;
 end if;
 return coalesce((
  select jsonb_agg(jsonb_build_object('school_id',s.school_id,'school_name',sc.name,
   'status',coalesce(r.status,'blocked'),'request_id',r.request_id) order by lower(sc.name),sc.id)
  from public.school_students s
  join public.schools sc on sc.id=s.school_id and sc.status='active'
  join public.school_memberships m on m.school_id=s.school_id and m.user_id=s.user_id and m.role='student' and not m.active
  left join lateral (
   select x.status,x.request_id from schools_private.student_access_requests x
    where x.school_id=s.school_id and x.student_id=s.id and x.requester_id=caller
    order by x.requested_at desc,x.request_id desc limit 1
  ) raw on true
  left join lateral (
   select raw.status,raw.request_id where raw.status in ('pending','declined')
  ) r on true
  where s.user_id=caller and (p_school_id is null or s.school_id=p_school_id)
 ),'[]'::jsonb);
end $$;

create function schools_private.review_student_access_requests(p_school_id uuid,p_request_id uuid,p_decision text,p_branch_id uuid)
returns jsonb language plpgsql security definer set search_path='' as $$
declare r schools_private.student_access_requests%rowtype; usr uuid; locked_class uuid; current_active boolean; result text;
begin
 if not coalesce(schools_private.has_role(p_school_id,array['owner','administrator']::public.school_role[]),false)
  then raise exception 'School administrator authorization required' using errcode='42501';end if;
 if p_branch_id is not null and not exists(select from public.school_branches where school_id=p_school_id and id=p_branch_id) then
  raise exception 'Branch is not available in this school' using errcode='22023';end if;
 if p_request_id is null and p_decision is null then
  return coalesce((
   select jsonb_agg(to_jsonb(q) order by q.requested_at,q.request_id) from (
    select a.request_id,s.id student_id,s.display_name student_name,s.student_number,a.requested_at
    from schools_private.student_access_requests a join public.school_students s
      on s.school_id=a.school_id and s.id=a.student_id and s.user_id=a.requester_id
    join public.school_classes c on c.school_id=s.school_id and c.id=s.class_id
    join public.school_memberships m on m.school_id=a.school_id and m.user_id=a.requester_id and m.role='student' and not m.active
    where a.school_id=p_school_id and a.status='pending' and (p_branch_id is null or c.branch_id=p_branch_id)
   ) q
  ),'[]'::jsonb);
 end if;
 if p_request_id is null or p_decision is null or p_decision not in ('approve','decline') then
  raise exception 'Choose approve or decline' using errcode='22023';end if;
 select * into r from schools_private.student_access_requests where school_id=p_school_id and request_id=p_request_id;
 if not found then raise exception 'Student access request unavailable' using errcode='42501';end if;
 select c.id into locked_class from public.school_students s join public.school_classes c on c.school_id=s.school_id and c.id=s.class_id
  where s.school_id=p_school_id and s.id=r.student_id and (p_branch_id is null or c.branch_id=p_branch_id) for share of c;
 if not found then raise exception 'Student access request unavailable in this branch' using errcode='42501';end if;
 select s.user_id into usr from public.school_students s where s.school_id=p_school_id and s.id=r.student_id and s.class_id=locked_class for update;
 if not found then raise exception 'Student class changed. Refresh student access requests.' using errcode='40001';end if;
 if usr is distinct from r.requester_id then raise exception 'The linked login changed. Refresh student access requests.' using errcode='40001';end if;
 select m.active into current_active from public.school_memberships m where m.school_id=p_school_id and m.user_id=r.requester_id and m.role='student' for update;
 if current_active is distinct from false then raise exception 'The login status changed. Refresh student access requests.' using errcode='40001';end if;
 result:=case when p_decision='approve' then 'approved' else 'declined' end;
 update schools_private.student_access_requests set status=result,decided_at=clock_timestamp(),decided_by=auth.uid()
  where school_id=p_school_id and request_id=p_request_id and status='pending';
 if not found then raise exception 'The request was already resolved. Refresh student access requests.' using errcode='40001';end if;
 if result='approved' then
  update public.school_memberships set active=true where school_id=p_school_id and user_id=r.requester_id and role='student' and not active;
  if not found then raise exception 'The login status changed. Refresh student access requests.' using errcode='40001';end if;
 end if;
 insert into schools_private.audit_log(school_id,actor_id,action,target_id,subject_user_id)
 values(p_school_id,auth.uid(),'student_login.access_'||result,r.student_id,r.requester_id);
 return jsonb_build_object('request_id',p_request_id,'status',result);
end $$;

revoke all on function schools_private.my_student_access_requests(uuid,boolean),schools_private.review_student_access_requests(uuid,uuid,text,uuid) from public,anon,authenticated;
grant execute on function schools_private.my_student_access_requests(uuid,boolean),schools_private.review_student_access_requests(uuid,uuid,text,uuid) to authenticated;
create function public.schools_my_student_access_requests(p_school_id uuid default null,p_submit boolean default false)
returns jsonb language sql security invoker set search_path='' as $$
 select schools_private.my_student_access_requests(p_school_id,p_submit)
$$;
create function public.schools_review_student_access_requests(p_school_id uuid,p_request_id uuid default null,p_decision text default null,p_branch_id uuid default null)
returns jsonb language sql security invoker set search_path='' as $$
 select schools_private.review_student_access_requests(p_school_id,p_request_id,p_decision,p_branch_id)
$$;
revoke all on function public.schools_my_student_access_requests(uuid,boolean),public.schools_review_student_access_requests(uuid,uuid,text,uuid) from public,anon,authenticated;
grant execute on function public.schools_my_student_access_requests(uuid,boolean),public.schools_review_student_access_requests(uuid,uuid,text,uuid) to authenticated;

commit;
