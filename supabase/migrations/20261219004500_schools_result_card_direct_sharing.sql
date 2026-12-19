begin;
alter table schools_private.exam_result_card_issues add column marks_shared_until timestamptz
 check(marks_shared_until is null or (marks_shared_until>issued_at and marks_shared_until<=issued_at+interval '31 days'));
-- This deliberately does not turn existing QR codes into share links.
create function public.schools_issue_shared_exam_result_card(p_school_id uuid,p_exam_id uuid,p_legacy boolean default false)
returns jsonb language plpgsql security definer set search_path='' as $$
declare result jsonb; expiry timestamptz;
begin
 result:=public.schools_issue_exam_result_card(p_school_id,p_exam_id,p_legacy);
 update schools_private.exam_result_card_issues i set marks_shared_until=i.issued_at+interval '30 days'
 where i.school_id=p_school_id and i.token_hash=extensions.digest(result->>'token','sha256') and i.marks_shared_until is null
 returning i.marks_shared_until into expiry;
 if expiry is null then raise exception 'Shared result unavailable' using errcode='42501';end if;
 return result||jsonb_build_object('marks_shared_until',expiry);
end;
$$;
revoke all on function public.schools_issue_shared_exam_result_card(uuid,uuid,boolean) from public,anon,authenticated,service_role;
grant execute on function public.schools_issue_shared_exam_result_card(uuid,uuid,boolean) to authenticated;

create or replace function public.schools_verify_exam_result_card(p_token text) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare matched jsonb;
begin
 if p_token is null or length(p_token)<>64 or p_token!~'^[0-9a-f]{64}$' then
  return jsonb_build_object('verified',false);
 end if;
 select jsonb_build_object('verified',true,'school_name',s.school_name,'exam_name',s.exam_name,
  'issued_at',i.issued_at,'reference',i.reference)||
  case when i.marks_shared_until>statement_timestamp() then
   jsonb_build_object('marks_shared_until',i.marks_shared_until,'subjects',s.subjects)
  else '{}'::jsonb end
 into matched
 from schools_private.exam_result_card_issues i
 cross join lateral schools_private.exam_result_card_snapshot(i.school_id,i.student_id,i.exam_id,i.legacy) s
 where i.token_hash=extensions.digest(p_token,'sha256') and i.snapshot_hash=s.snapshot_hash;
 return coalesce(matched,jsonb_build_object('verified',false));
end;
$$;
revoke all on function public.schools_verify_exam_result_card(text) from public,anon,authenticated,service_role;
grant execute on function public.schools_verify_exam_result_card(text) to anon,authenticated;
commit;
