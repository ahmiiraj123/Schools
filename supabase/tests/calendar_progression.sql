\set ON_ERROR_STOP on
begin;
insert into auth.users values ('00000000-0000-0000-0000-000000000020'),('00000000-0000-0000-0000-000000000021'),('00000000-0000-0000-0000-000000000023');
insert into public.schools(id,name,slug,status) values ('00000000-0000-0000-0000-000000000001','Synthetic','synthetic','active');
insert into public.school_memberships values ('00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000020','owner',true),('00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000021','teacher',true),('00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000023','parent',true);
insert into public.school_branches values ('00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000004','Demo');
insert into public.school_classes values ('00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000003','00000000-0000-0000-0000-000000000004','101','2099');
insert into schools_private.teacher_classes values ('00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000003','00000000-0000-0000-0000-000000000021');
insert into public.school_students(school_id,id,class_id,student_number,display_name) values ('00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000022','00000000-0000-0000-0000-000000000003','S1','Synthetic');
insert into schools_private.guardians values ('00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000022','00000000-0000-0000-0000-000000000023',now());

insert into auth.users values ('00000000-0000-0000-0000-000000000025');
insert into public.school_memberships values ('00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000025','parent',true);
insert into public.school_classes(school_id,id,branch_id,name,academic_year) values ('00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000004','00000000-0000-0000-0000-000000000004','102','2100');
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000020',true);
insert into public.school_calendar_events(school_id,title,starts_at,ends_at,published)
values ('00000000-0000-0000-0000-000000000001','Published event','2099-01-01 10:00Z','2099-01-01 11:00Z',true),('00000000-0000-0000-0000-000000000001','Draft event','2099-01-02 10:00Z','2099-01-02 11:00Z',false);
insert into public.school_student_progression(school_id,student_id,from_class_id,to_class_id,decision,effective_day)
values ('00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000022','00000000-0000-0000-0000-000000000003','00000000-0000-0000-0000-000000000004','promote','2100-01-01');
do $$ begin if (select class_id from public.school_students where id='00000000-0000-0000-0000-000000000022') <> '00000000-0000-0000-0000-000000000003' then raise exception 'student class silently changed'; end if;end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000023',true);
do $$ begin
 if (select count(id) from public.school_calendar_events)<>1 or (select count(id) from public.school_student_progression)<>1 then raise exception 'guardian scope incorrect'; end if;
 begin
 insert into public.school_calendar_events(school_id,title,starts_at,ends_at) values ('00000000-0000-0000-0000-000000000001','No','2099-01-01 10:00Z','2099-01-01 11:00Z');
 raise exception 'parent can write event'; exception when insufficient_privilege then null; end;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000025',true);
do $$ begin if exists(select id from public.school_student_progression) then raise exception 'unlinked parent saw decisions'; end if; end $$;
set local role anon;
do $$ begin if has_column_privilege(current_user,'public.school_calendar_events','title','SELECT') then raise exception 'anonymous event access'; end if; end $$;
rollback;
