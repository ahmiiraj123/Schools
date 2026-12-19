begin;
alter table schools_private.exam_result_card_issues add column marks_shared_link boolean not null default false
 check(not marks_shared_link or marks_shared_until is null);

-- Separate issuance: existing private cards and earlier timed-consent cards retain their original scope.
create function public.schools_issue_linked_exam_result_card(p_school_id uuid,p_exam_id uuid,p_legacy boolean default false)
returns jsonb language plpgsql security definer set search_path='' as $$
declare result jsonb;
begin
 result:=public.schools_issue_exam_result_card(p_school_id,p_exam_id,p_legacy);
 update schools_private.exam_result_card_issues i set marks_shared_link=true
 where i.school_id=p_school_id and i.token_hash=extensions.digest(result->>'token','sha256') and not i.marks_shared_link;
 if not found then raise exception 'Shared result unavailable' using errcode='42501';end if;
 return result;
end;
$$;
revoke all on function public.schools_issue_linked_exam_result_card(uuid,uuid,boolean) from public,anon,authenticated,service_role;
grant execute on function public.schools_issue_linked_exam_result_card(uuid,uuid,boolean) to authenticated;

create or replace function public.schools_verify_exam_result_card(p_token text) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare matched jsonb;
begin
 if p_token is null or length(p_token)<>64 or p_token!~'^[0-9a-f]{64}$' then
  return jsonb_build_object('verified',false);
 end if;
 select jsonb_build_object('verified',true,'school_name',s.school_name,'exam_name',s.exam_name,
  'issued_at',i.issued_at,'reference',i.reference,'result_released_on',release.date_in_school)||
  case when i.marks_shared_link then
   jsonb_build_object('marks_access','link','subjects',s.subjects)
  when i.marks_shared_until>statement_timestamp() then
   jsonb_build_object('marks_shared_until',i.marks_shared_until,'subjects',s.subjects)
  else '{}'::jsonb end
 into matched
 from schools_private.exam_result_card_issues i
 cross join lateral schools_private.exam_result_card_snapshot(i.school_id,i.student_id,i.exam_id,i.legacy) s
 left join lateral (
  select to_char(max(coalesce(e.results_published_at,e.scheduled_at)) at time zone schools_private.planning_zone(i.school_id),'YYYY-MM-DD') date_in_school
  from public.school_exam_results r
  join public.school_exams e on e.school_id=r.school_id and e.id=r.exam_id and e.class_id=r.class_id
  where r.school_id=i.school_id and r.student_id=i.student_id and e.published
   and ((i.legacy and e.id=i.exam_id and e.group_id is null) or (not i.legacy and e.group_id=i.exam_id))
 ) release on true
 where i.token_hash=extensions.digest(p_token,'sha256') and i.snapshot_hash=s.snapshot_hash;
 return coalesce(matched,jsonb_build_object('verified',false));
end;
$$;
revoke all on function public.schools_verify_exam_result_card(text) from public,anon,authenticated,service_role;
grant execute on function public.schools_verify_exam_result_card(text) to anon,authenticated;
commit;
