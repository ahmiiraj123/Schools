begin;

create function schools_private.move_student_class(p_school_id uuid,p_student_id uuid,p_class_id uuid,p_expected_class_id uuid)
returns jsonb language plpgsql security definer set search_path='' as $$
declare source_id uuid; locked_source uuid; source_branch uuid; destination_branch uuid;
begin
 if not coalesce(schools_private.has_role(p_school_id,array['owner','administrator']::public.school_role[]),false) then
  raise exception 'School owner or administrator required.' using errcode='42501';
 end if;
 -- Match batch promotion's lock ordering to serialize the two roster mutations.
 perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(p_school_id::text,8611));
 select class_id into source_id from public.school_students where school_id=p_school_id and id=p_student_id;
 if not found then raise exception 'Student record is unavailable.' using errcode='22023'; end if;
 if source_id is distinct from p_expected_class_id then raise exception 'The student changed classes. Reopen the profile.' using errcode='40001'; end if;
 perform 1 from public.school_classes where school_id=p_school_id and id in (source_id,p_class_id) order by id for update;
 select branch_id into source_branch from public.school_classes where school_id=p_school_id and id=source_id;
 select branch_id into destination_branch from public.school_classes where school_id=p_school_id and id=p_class_id;
 if source_branch is null or destination_branch is distinct from source_branch or source_id=p_class_id then
  raise exception 'Choose a different class in the same school branch.' using errcode='22023';
 end if;
 select class_id into locked_source from public.school_students where school_id=p_school_id and id=p_student_id for update;
 if locked_source is distinct from source_id then
  raise exception 'The student changed classes. Reopen the profile and try again.' using errcode='40001';
 end if;
 -- Existing class-history trigger records the destination; historical work,
 -- lesson attendance and the student's identity remain unchanged.
 update public.school_students set class_id=p_class_id where school_id=p_school_id and id=p_student_id;
 insert into schools_private.audit_log(school_id,actor_id,action,target_id)
 values(p_school_id,auth.uid(),'student.class_moved',p_student_id);
 return jsonb_build_object('student_id',p_student_id,'class_id',p_class_id);
end $$;

create function schools_private.delete_unused_student(p_school_id uuid,p_student_id uuid,p_expected_class_id uuid)
returns jsonb language plpgsql security definer set search_path='' as $$
declare student public.school_students%rowtype; history schools_private.student_class_history%rowtype;
 dependency record; linked boolean; history_count bigint;
begin
 if not coalesce(schools_private.has_role(p_school_id,array['owner','administrator']::public.school_role[]),false) then
  raise exception 'School owner or administrator required.' using errcode='42501';
 end if;
 perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(p_school_id::text,8611));
 -- FOR UPDATE also waits for existing FK references to commit and bars new FK
 -- references until delete commits. The history row needs the same guard.
 select * into student from public.school_students where school_id=p_school_id and id=p_student_id for update;
 if not found then raise exception 'Student record is unavailable.' using errcode='22023'; end if;
 if student.class_id is distinct from p_expected_class_id then raise exception 'The student changed classes. Reopen the profile.' using errcode='40001'; end if;
 if student.user_id is not null then
  raise exception 'Student has a linked login. No records were deleted.' using errcode='23503';
 end if;
 perform 1 from schools_private.student_class_history h where h.school_id=p_school_id and h.student_id=p_student_id order by h.class_id for update;
 select count(*) into history_count from schools_private.student_class_history where school_id=p_school_id and student_id=p_student_id;
 if history_count<>1 or exists (select from schools_private.assignment_audit a where a.school_id=p_school_id and a.student_id=p_student_id) then
  raise exception 'Student has linked records or class history. No records were deleted.' using errcode='23503';
 end if;
 select * into history from schools_private.student_class_history
  where school_id=p_school_id and student_id=p_student_id and class_id=student.class_id;
 if not found then raise exception 'Student class history could not be verified. No records were deleted.' using errcode='23503'; end if;
 -- Check the real scoped key columns, not inferred names or only today's
 -- cascades. The baseline class-history row is the sole permitted cascade.
 -- Then check every dependent relation of that row, including homework,
 -- exam results, and even started quizzes without a final submission.
 for dependency in
  select c.confrelid, pg_catalog.format('%I.%I',ns.nspname,rel.relname) as qualified_table,
   pg_catalog.string_agg(pg_catalog.format('x.%I = ($1).%I',child.attname,parent.attname),' and ' order by k.pos) as match_key
  from pg_catalog.pg_constraint c
  join pg_catalog.pg_class rel on rel.oid=c.conrelid
  join pg_catalog.pg_namespace ns on ns.oid=rel.relnamespace
  cross join lateral pg_catalog.unnest(c.conkey) with ordinality as k(child_col,pos)
  join pg_catalog.pg_attribute child on child.attrelid=c.conrelid and child.attnum=k.child_col
  join pg_catalog.pg_attribute parent on parent.attrelid=c.confrelid and parent.attnum=c.confkey[k.pos]
  where c.contype='f' and c.confrelid in ('public.school_students'::regclass,'schools_private.student_class_history'::regclass)
   and c.conrelid<>'schools_private.student_class_history'::regclass
  group by c.oid,c.confrelid,ns.nspname,rel.relname
 loop
  if dependency.confrelid='public.school_students'::regclass then
   execute 'select exists(select from '||dependency.qualified_table||' x where '||dependency.match_key||')' into linked using student;
  else
   execute 'select exists(select from '||dependency.qualified_table||' x where '||dependency.match_key||')' into linked using history;
  end if;
  if linked then raise exception 'Student has linked records. No records were deleted.' using errcode='23503'; end if;
 end loop;
 delete from public.school_students where school_id=p_school_id and id=p_student_id;
 insert into schools_private.audit_log(school_id,actor_id,action,target_id)
 values(p_school_id,auth.uid(),'student.unused_deleted',p_student_id);
 return jsonb_build_object('student_id',p_student_id,'deleted',true);
end $$;

create function schools_private.manage_student_record(p_school_id uuid,p_student_id uuid,p_action text,p_class_id uuid,p_expected_class_id uuid)
returns jsonb language plpgsql security definer set search_path='' as $$
declare current_class uuid; branch uuid;
begin
 if not coalesce(schools_private.has_role(p_school_id,array['owner','administrator']::public.school_role[]),false) then
  raise exception 'School owner or administrator required.' using errcode='42501';
 end if;
 if p_action='move' and p_expected_class_id is not null and p_class_id is not null then
  return schools_private.move_student_class(p_school_id,p_student_id,p_class_id,p_expected_class_id);
 elsif p_action='delete' and p_expected_class_id is not null and p_class_id is null then
  return schools_private.delete_unused_student(p_school_id,p_student_id,p_expected_class_id);
 elsif p_action='context' and p_class_id is null and p_expected_class_id is null then
  select s.class_id,c.branch_id into current_class,branch
  from public.school_students s join public.school_classes c on c.school_id=s.school_id and c.id=s.class_id
  where s.school_id=p_school_id and s.id=p_student_id;
  if not found then raise exception 'Student record is unavailable.' using errcode='22023'; end if;
  return jsonb_build_object('student_id',p_student_id,'class_id',current_class,'classes',coalesce((
   select jsonb_agg(jsonb_build_object('id',c.id,'name',c.name,'academic_year',c.academic_year) order by c.name,c.academic_year,c.id)
   from public.school_classes c where c.school_id=p_school_id and c.branch_id=branch and c.id<>current_class
  ),'[]'::jsonb));
 end if;
 raise exception 'Invalid student record action. Reopen the profile and try again.' using errcode='22023';
end $$;

revoke all on function schools_private.move_student_class(uuid,uuid,uuid,uuid),
 schools_private.delete_unused_student(uuid,uuid,uuid),schools_private.manage_student_record(uuid,uuid,text,uuid,uuid) from public,anon,authenticated;
grant execute on function schools_private.manage_student_record(uuid,uuid,text,uuid,uuid) to authenticated;
create function public.schools_manage_student_record(p_school_id uuid,p_student_id uuid,p_action text default 'context',
 p_class_id uuid default null,p_expected_class_id uuid default null)
returns jsonb language sql security invoker set search_path='' as $$
 select schools_private.manage_student_record(p_school_id,p_student_id,p_action,p_class_id,p_expected_class_id)
$$;
revoke all on function public.schools_manage_student_record(uuid,uuid,text,uuid,uuid) from public,anon;
grant execute on function public.schools_manage_student_record(uuid,uuid,text,uuid,uuid) to authenticated;
notify pgrst, 'reload schema';
commit;
