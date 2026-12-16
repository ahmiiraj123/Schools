begin;
-- Each batch is a single transaction, using the same authorization, locks, audit
-- and time-window checks as one mark. A rejected mark rolls back the entire batch.
create function public.schools_mark_lesson_attendance_bulk(p_school_id uuid,p_lesson_id uuid,p_marks jsonb)
returns jsonb language plpgsql security invoker set search_path='' as $$
declare choice record; copied integer:=0;
begin
 if p_school_id is null or p_lesson_id is null or jsonb_typeof(p_marks) is distinct from 'array' or pg_column_size(p_marks)>150000 then
  raise exception 'Invalid lesson attendance batch' using errcode='22023';end if;
 if jsonb_array_length(p_marks) not between 1 and 1000 then
  raise exception 'Choose between 1 and 1000 attendance marks' using errcode='22023';end if;
 if exists(select from jsonb_array_elements(p_marks) r where jsonb_typeof(r)<>'object'
   or coalesce(r->>'student_id','')!~*'^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$'
   or coalesce(r->>'status','') not in ('present','absent','late','excused')) then
  raise exception 'Invalid pupil or attendance status' using errcode='22023';end if;
 if exists(select from jsonb_array_elements(p_marks) r group by (r->>'student_id')::uuid having count(*)>1) then
  raise exception 'Each pupil can only be marked once per batch' using errcode='22023';end if;
 for choice in select (r->>'student_id')::uuid as student_id,r->>'status' as status
  from jsonb_array_elements(p_marks) r order by 1 loop
  perform public.schools_mark_lesson_attendance(p_school_id,p_lesson_id,choice.student_id,choice.status);
  copied:=copied+1;
 end loop;
 return jsonb_build_object('saved_count',copied);
end $$;
revoke all on function public.schools_mark_lesson_attendance_bulk(uuid,uuid,jsonb) from public,anon,authenticated,service_role;
grant execute on function public.schools_mark_lesson_attendance_bulk(uuid,uuid,jsonb) to authenticated;
commit;
