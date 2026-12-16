begin;
create function schools_private.student_profile_requests_scoped(p_school_id uuid,p_branch_id uuid,p_limit integer,p_offset integer)
returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
 if not coalesce(schools_private.student_profile_staff(p_school_id),false) then
  raise exception 'School administrator authorization required' using errcode='42501';
 end if;
 if p_branch_id is null then return schools_private.student_profile_requests(p_school_id,p_limit,p_offset);end if;
 if not exists(select from public.school_branches b where b.school_id=p_school_id and b.id=p_branch_id)
   or coalesce(p_limit,0) not between 1 and 50 or coalesce(p_offset,-1) not between 0 and 1000000 then
  raise exception 'Invalid request page or branch' using errcode='22023';
 end if;
 return (select coalesce(jsonb_agg(to_jsonb(q) order by q.requested_at,q.id),'[]') from (
  select r.id,r.student_id,s.student_number,s.display_name,r.requested_at,r.status,r.base_values,r.changes
  from schools_private.student_profile_change_requests r
  join public.school_students s on s.school_id=r.school_id and s.id=r.student_id
  join public.school_classes c on c.school_id=s.school_id and c.id=s.class_id
  where r.school_id=p_school_id and c.branch_id=p_branch_id and r.status='pending'
  order by r.requested_at,r.id limit p_limit offset p_offset
 ) q);
end $$;

create function schools_private.review_student_profile_change_scoped(p_school_id uuid,p_branch_id uuid,p_request_id uuid,p_decision text)
returns jsonb language plpgsql security definer set search_path='' as $$
begin
 if not coalesce(schools_private.student_profile_staff(p_school_id),false) then
  raise exception 'School administrator authorization required' using errcode='42501';
 end if;
 if p_branch_id is not null then
  perform 1 from schools_private.student_profile_change_requests r
   join public.school_students s on s.school_id=r.school_id and s.id=r.student_id
   join public.school_classes c on c.school_id=s.school_id and c.id=s.class_id
   where r.school_id=p_school_id and r.id=p_request_id and c.branch_id=p_branch_id for share of c for update of s;
  if not found then raise exception 'This request is unavailable in the selected branch' using errcode='42501';end if;
 end if;
 return schools_private.review_student_profile_change(p_school_id,p_request_id,p_decision);
end $$;

create function public.schools_student_profile_requests_scoped(p_school_id uuid,p_branch_id uuid default null,p_limit integer default 25,p_offset integer default 0)
returns jsonb language sql stable security invoker set search_path='' as $$
 select schools_private.student_profile_requests_scoped(p_school_id,p_branch_id,p_limit,p_offset)
$$;
create function public.schools_review_student_profile_change_scoped(p_school_id uuid,p_branch_id uuid,p_request_id uuid,p_decision text)
returns jsonb language sql security invoker set search_path='' as $$
 select schools_private.review_student_profile_change_scoped(p_school_id,p_branch_id,p_request_id,p_decision)
$$;
revoke all on function schools_private.student_profile_requests_scoped(uuid,uuid,integer,integer),schools_private.review_student_profile_change_scoped(uuid,uuid,uuid,text),
 public.schools_student_profile_requests_scoped(uuid,uuid,integer,integer),public.schools_review_student_profile_change_scoped(uuid,uuid,uuid,text) from public,anon,authenticated;
grant execute on function schools_private.student_profile_requests_scoped(uuid,uuid,integer,integer),schools_private.review_student_profile_change_scoped(uuid,uuid,uuid,text),
 public.schools_student_profile_requests_scoped(uuid,uuid,integer,integer),public.schools_review_student_profile_change_scoped(uuid,uuid,uuid,text) to authenticated;
commit;
