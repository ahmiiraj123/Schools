begin;
create or replace function public.schools_verify_exam_result_card(p_token text) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare matched jsonb;
begin
 if p_token is null or length(p_token)<>64 or p_token!~'^[0-9a-f]{64}$' then
  return jsonb_build_object('verified',false);
 end if;
 select jsonb_build_object('verified',true,'school_name',s.school_name,'exam_name',s.exam_name,
  'issued_at',i.issued_at,'reference',i.reference,'result_released_on',release.date_in_school)||
  case when i.marks_shared_until>statement_timestamp() then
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
