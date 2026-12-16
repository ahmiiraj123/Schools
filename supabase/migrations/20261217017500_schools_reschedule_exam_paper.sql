begin;

-- Protect all paper dates, including legacy exams and direct table updates.
-- A combined date update and result publication is also forbidden.
create function schools_private.lock_published_exam_schedule()
returns trigger language plpgsql set search_path='' as $$
begin
 if new.scheduled_at is distinct from old.scheduled_at and (old.published or new.published) then
  raise exception 'The exam date is locked because results are published.' using errcode='55000';
 end if;
 return new;
end $$;
revoke all on function schools_private.lock_published_exam_schedule() from public,anon,authenticated;
create trigger lock_published_exam_schedule before update of scheduled_at on public.school_exams
 for each row execute function schools_private.lock_published_exam_schedule();

create function schools_private.reschedule_exam_paper(
 p_school_id uuid,p_branch_id uuid,p_paper_id uuid,p_expected_scheduled_at timestamptz,p_scheduled_at timestamptz)
returns boolean language plpgsql security definer set search_path='' as $$
declare paper public.school_exams%rowtype;
begin
 if auth.uid() is null or not coalesce(schools_private.academic_lead(p_school_id),false) then
  raise exception 'Exam management access required' using errcode='42501';end if;
 if p_expected_scheduled_at is null or not isfinite(p_expected_scheduled_at) or p_scheduled_at is null or not isfinite(p_scheduled_at)
  then raise exception 'Enter a valid exam date and time' using errcode='22023';end if;
 select e.* into paper
 from public.school_exams e join public.school_classes c on c.school_id=e.school_id and c.id=e.class_id
 where e.school_id=p_school_id and e.id=p_paper_id and (p_branch_id is null or c.branch_id=p_branch_id)
 for update of e for share of c;
 if not found then raise exception 'Exam paper is not available in this branch' using errcode='42501';end if;
 if paper.published then raise exception 'The exam date is locked because results are published.' using errcode='55000';end if;
 if paper.scheduled_at=p_scheduled_at then return true;end if;
 if paper.scheduled_at is distinct from p_expected_scheduled_at then
  raise exception 'This paper date changed. Refresh and review the current date.' using errcode='40001';end if;
 update public.school_exams set scheduled_at=p_scheduled_at where school_id=p_school_id and id=p_paper_id;
 perform schools_private.log_write(p_school_id,'exam.paper_rescheduled',p_paper_id);
 return true;
end $$;
revoke all on function schools_private.reschedule_exam_paper(uuid,uuid,uuid,timestamptz,timestamptz) from public,anon,authenticated;
grant execute on function schools_private.reschedule_exam_paper(uuid,uuid,uuid,timestamptz,timestamptz) to authenticated;
create function public.schools_reschedule_exam_paper(
 p_school_id uuid,p_branch_id uuid,p_paper_id uuid,p_expected_scheduled_at timestamptz,p_scheduled_at timestamptz)
returns boolean language sql security invoker set search_path='' as $$
 select schools_private.reschedule_exam_paper(p_school_id,p_branch_id,p_paper_id,p_expected_scheduled_at,p_scheduled_at)
$$;
revoke all on function public.schools_reschedule_exam_paper(uuid,uuid,uuid,timestamptz,timestamptz) from public,anon,authenticated;
grant execute on function public.schools_reschedule_exam_paper(uuid,uuid,uuid,timestamptz,timestamptz) to authenticated;
commit;
