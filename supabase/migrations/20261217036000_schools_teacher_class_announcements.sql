begin;
-- Class messages have their own store and no school-wide audience, receipt or outbound delivery.
create table schools_private.teacher_class_announcements (
 school_id uuid not null,
 id uuid not null default gen_random_uuid(),
 class_id uuid not null,
 teacher_user_id uuid references auth.users(id) on delete set null,
 title text not null check(char_length(btrim(title)) between 1 and 120),
 body text not null check(char_length(btrim(body)) between 1 and 1000),
 published_at timestamptz not null default statement_timestamp(),
 primary key(school_id,id),
 foreign key(school_id,class_id) references public.school_classes(school_id,id) on delete cascade
);
alter table schools_private.teacher_class_announcements enable row level security;
revoke all on schools_private.teacher_class_announcements from public,anon,authenticated;
create index teacher_class_announcements_inbox on schools_private.teacher_class_announcements(school_id,class_id,published_at desc,id desc);

create function public.schools_class_announcements(p_school_id uuid,p_branch_id uuid default null,
 p_action text default 'list',p_input jsonb default '{}')
returns jsonb language plpgsql security definer set search_path='' as $$
declare
 actor uuid:=auth.uid();
 teacher boolean:=coalesce(schools_private.has_role(p_school_id,array['teacher']::public.school_role[]),false);
 pupil boolean:=coalesce(schools_private.has_role(p_school_id,array['student']::public.school_role[]),false);
 manager boolean:=coalesce(schools_private.has_role(p_school_id,array['owner','principal','vice_principal','administrator']::public.school_role[]),false);
 class_key uuid; title_text text; body_text text; page_limit integer; page_offset integer; notice_id uuid;
begin
 if actor is null or not (teacher or pupil or manager) then
  raise exception 'Class announcements are not available for this account.' using errcode='42501';
 end if;
 if p_branch_id is not null and not exists(select from public.school_branches where school_id=p_school_id and id=p_branch_id) then
  raise exception 'Selected branch is not available.' using errcode='22023';
 end if;
 if p_action='classes' then
  if not teacher then raise exception 'Teacher access required.' using errcode='42501';end if;
  return (select coalesce(jsonb_agg(to_jsonb(x) order by lower(x.class_name),x.class_id),'[]'::jsonb) from (
   select c.id class_id,c.name class_name,b.name branch_name from public.school_classes c
   join public.school_branches b on b.school_id=c.school_id and b.id=c.branch_id
   where c.school_id=p_school_id and (p_branch_id is null or c.branch_id=p_branch_id)
   and exists(select from public.school_teacher_subjects t where t.school_id=c.school_id and t.class_id=c.id and t.teacher_user_id=actor)
  ) x);
 elsif p_action='post' then
  if not teacher then raise exception 'Teacher access required.' using errcode='42501';end if;
  if jsonb_typeof(p_input) is distinct from 'object' or p_input-'class_id'-'title'-'body'<>'{}'::jsonb
  or coalesce(p_input->>'class_id','') !~ '^[0-9a-fA-F]{8}(-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}$'
  or jsonb_typeof(p_input->'title') is distinct from 'string' or jsonb_typeof(p_input->'body') is distinct from 'string' then
   raise exception 'Choose one class, a title and a message.' using errcode='22023';
  end if;
  class_key:=(p_input->>'class_id')::uuid; title_text:=btrim(p_input->>'title');body_text:=btrim(p_input->>'body');
  if char_length(title_text) not between 1 and 120 or char_length(body_text) not between 1 and 1000 then
   raise exception 'Enter a title and message within the length limits.' using errcode='22023';
  end if;
  -- Lock the current subject assignment for this statement, not a historical timetable or legacy class link.
  perform 1 from public.school_teacher_subjects t join public.school_classes c on c.school_id=t.school_id and c.id=t.class_id
   where t.school_id=p_school_id and t.class_id=class_key and t.teacher_user_id=actor
    and (p_branch_id is null or c.branch_id=p_branch_id) limit 1 for key share of t,c;
  if not found then raise exception 'This class is not currently linked to you in the selected view.' using errcode='42501';end if;
  insert into schools_private.teacher_class_announcements(school_id,class_id,teacher_user_id,title,body)
   values(p_school_id,class_key,actor,title_text,body_text) returning id into notice_id;
  return jsonb_build_object('id',notice_id);
 elsif p_action='list' then
  if jsonb_typeof(p_input) is distinct from 'object' or p_input-'limit'-'offset'<>'{}'::jsonb
  or coalesce(p_input->>'limit','25') !~ '^[0-9]{1,2}$' or coalesce(p_input->>'offset','0') !~ '^[0-9]{1,6}$' then
   raise exception 'Invalid class announcement page.' using errcode='22023';
  end if;
  page_limit:=least(51,greatest(1,coalesce((p_input->>'limit')::integer,25)));
  page_offset:=coalesce((p_input->>'offset')::integer,0);
  return (select coalesce(jsonb_agg(to_jsonb(x) order by x.published_at desc,x.id desc),'[]'::jsonb) from (
   select a.id,a.title,a.body,a.published_at,c.id class_id,c.name class_name,b.name branch_name
   from schools_private.teacher_class_announcements a
   join public.school_classes c on c.school_id=a.school_id and c.id=a.class_id
   join public.school_branches b on b.school_id=c.school_id and b.id=c.branch_id
   where a.school_id=p_school_id and (p_branch_id is null or c.branch_id=p_branch_id)
   and (manager
    or teacher and exists(select from public.school_teacher_subjects t where t.school_id=a.school_id and t.class_id=a.class_id and t.teacher_user_id=actor)
    or pupil and exists(select from public.school_students s where s.school_id=a.school_id and s.class_id=a.class_id and s.user_id=actor))
   order by a.published_at desc,a.id desc limit page_limit offset page_offset
  ) x);
 end if;
 raise exception 'Unknown class announcement action.' using errcode='22023';
end $$;
revoke all on function public.schools_class_announcements(uuid,uuid,text,jsonb) from public,anon,authenticated;
grant execute on function public.schools_class_announcements(uuid,uuid,text,jsonb) to authenticated;
notify pgrst,'reload schema';
commit;
