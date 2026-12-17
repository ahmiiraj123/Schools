begin;
create table schools_private.public_admissions (
 id uuid primary key default gen_random_uuid(), school_id uuid not null, branch_id uuid not null,
 intended_grade text not null, contact_name text not null, contact_email text not null,
 created_at timestamptz not null default statement_timestamp(), reviewed_at timestamptz,
 foreign key(school_id,branch_id) references public.school_branches(school_id,id)
);
alter table schools_private.public_admissions enable row level security;
revoke all on schools_private.public_admissions from public,anon,authenticated,service_role;
create index on schools_private.public_admissions(school_id,created_at desc);
create function public.schools_public_admission_write(p_school uuid,p_branch uuid,p_grade text,p_name text,p_email text)
returns jsonb language plpgsql security definer set search_path='' as $$
declare email text:=lower(btrim(p_email)); name text:=btrim(p_name); grade text:=btrim(p_grade);
begin
 if not exists(select from public.schools s join public.school_branches b on b.school_id=s.id where s.id=p_school and s.status='active' and s.name='Dawn Science School' and b.id=p_branch)
 or email is null or length(email)>254 or email !~ '^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$'
 or name is null or length(name) not between 2 and 100 or name ~ '[[:cntrl:]]'
 or grade is null or length(grade) not between 1 and 40 or grade ~ '[[:cntrl:]]'
 then raise exception 'Invalid request' using errcode='22023';end if;
 perform pg_advisory_xact_lock(hashtextextended('public_admissions:'||p_school::text,0));
 if exists(select from schools_private.public_admissions a where a.school_id=p_school and a.branch_id=p_branch and a.contact_email=email and lower(a.intended_grade)=lower(grade) and a.created_at>statement_timestamp()-interval '7 days')
 then return '{"received":true}'::jsonb;end if;
 if (select count(*) from schools_private.public_admissions a where a.school_id=p_school and a.created_at>statement_timestamp()-interval '24 hours')>=100
 or (select count(*) from schools_private.public_admissions a where a.school_id=p_school and a.contact_email=email and a.created_at>statement_timestamp()-interval '24 hours')>=5
 then raise exception 'Intake limit reached' using errcode='54000';end if;
 insert into schools_private.public_admissions(school_id,branch_id,intended_grade,contact_name,contact_email) values(p_school,p_branch,grade,name,email);
 return '{"received":true}'::jsonb;
end $$;
create function public.schools_review_public_admissions(p_school_id uuid,p_mark_reviewed uuid default null,p_offset integer default 0)
returns jsonb language plpgsql security definer set search_path='' as $$
begin
 if auth.uid() is null or not coalesce(schools_private.has_role(p_school_id,array['owner','administrator']::public.school_role[]),false) then raise exception 'Admissions review unavailable' using errcode='42501';end if;
 if p_offset is null or p_offset not between 0 and 100000 then raise exception 'Invalid page' using errcode='22023';end if;
 if p_mark_reviewed is not null then
  update schools_private.public_admissions set reviewed_at=coalesce(reviewed_at,statement_timestamp()) where school_id=p_school_id and id=p_mark_reviewed;
  if not found then raise exception 'Application unavailable' using errcode='42501';end if;
 end if;
 return (select coalesce(jsonb_agg(to_jsonb(q) order by q.created_at desc,q.id desc),'[]'::jsonb) from (
 select a.id,a.intended_grade,a.contact_name,a.contact_email,a.created_at,a.reviewed_at,b.name branch_name
 from schools_private.public_admissions a join public.school_branches b on b.school_id=a.school_id and b.id=a.branch_id
 where a.school_id=p_school_id order by a.created_at desc,a.id desc limit 51 offset p_offset) q);
end $$;
revoke all on function public.schools_public_admission_write(uuid,uuid,text,text,text),public.schools_review_public_admissions(uuid,uuid,integer) from public,anon,authenticated,service_role;
grant execute on function public.schools_public_admission_write(uuid,uuid,text,text,text) to service_role;
grant execute on function public.schools_review_public_admissions(uuid,uuid,integer) to authenticated;
notify pgrst,'reload schema';
commit;
