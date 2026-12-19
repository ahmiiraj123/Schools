begin;
-- Deliberately reuse the verified-link and per-child advisory locks in the
-- single-child entry point. An exception rolls back every insert in the batch.
create function public.schools_request_guardian_leave_batch(
 p_school_id uuid,p_student_ids uuid[],p_day date,p_ends_on date,p_from_time time,p_reason text
) returns jsonb language plpgsql security invoker set search_path='' as $$
declare pupil uuid; item jsonb; requests jsonb:='[]'::jsonb;
begin
 if auth.uid() is null then
  raise exception 'Linked child leave is not available' using errcode='42501';
 end if;
 if coalesce(array_ndims(p_student_ids),0)<>1 or cardinality(p_student_ids) not between 1 and 20
   or exists(select 1 from unnest(p_student_ids) s(id) where s.id is null)
   or (select count(distinct s.id) from unnest(p_student_ids) s(id))<>cardinality(p_student_ids) then
  raise exception 'Select between one and twenty different linked children.' using errcode='22023';
 end if;
 for pupil in select s.id from unnest(p_student_ids) s(id) order by s.id loop
  item:=public.schools_request_guardian_leave_range(p_school_id,pupil,p_day,p_ends_on,p_from_time,p_reason);
  requests:=requests||jsonb_build_array(item||jsonb_build_object('student_id',pupil));
 end loop;
 return jsonb_build_object('requests',requests);
end $$;
revoke all on function public.schools_request_guardian_leave_batch(uuid,uuid[],date,date,time,text) from public,anon,authenticated,service_role;
grant execute on function public.schools_request_guardian_leave_batch(uuid,uuid[],date,date,time,text) to authenticated;
notify pgrst,'reload schema';
commit;
