do $$
begin
  if to_regprocedure('public.rls_auto_enable()') is not null then
    execute 'revoke execute on function public.rls_auto_enable() from public, anon, authenticated';
  end if;
end
$$;
create function schools_private.block_academic_tenant_reassignment()
returns trigger language plpgsql security invoker set search_path=''
as $$
begin
  if new.school_id is distinct from old.school_id then
    raise exception 'A record cannot move to another school' using errcode='23514';
  end if;
  return new;
end
$$;
revoke all on function schools_private.block_academic_tenant_reassignment() from public, anon, authenticated;
create trigger academic_tenant_locked before update of school_id on public.school_subjects for each row execute function schools_private.block_academic_tenant_reassignment();
create trigger academic_tenant_locked before update of school_id on public.school_lessons for each row execute function schools_private.block_academic_tenant_reassignment();
create trigger academic_tenant_locked before update of school_id on public.school_assignments for each row execute function schools_private.block_academic_tenant_reassignment();
create trigger academic_tenant_locked before update of school_id on public.school_exams for each row execute function schools_private.block_academic_tenant_reassignment();
create trigger academic_tenant_locked before update of school_id on public.school_exam_results for each row execute function schools_private.block_academic_tenant_reassignment();
