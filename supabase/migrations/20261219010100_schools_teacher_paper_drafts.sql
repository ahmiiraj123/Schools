begin;
-- Keep existing owner-authored papers private even if the creator later has only
-- the Teacher role in this school. This new flag has no effect on owner drafts.
alter table schools_private.paper_drafts
 add column teacher_authored boolean not null default false;

create function schools_private.teacher_paper_links(p_school_id uuid,p_actor uuid)
returns table(class_name text,subject_id uuid,subject_name text)
language sql stable set search_path='' as $$
 select distinct left(c.name,80),s.id,s.name
 from public.school_teacher_subjects t
 join public.school_classes c on c.school_id=t.school_id and c.id=t.class_id
 join public.school_subjects s on s.school_id=t.school_id and s.id=t.subject_id
 where t.school_id=p_school_id and t.teacher_user_id=p_actor
$$;
revoke all on function schools_private.teacher_paper_links(uuid,uuid) from public,anon,authenticated,service_role;

-- Only the logo intended for printed papers is shared, never the owner's
-- letterhead contact fields, revision, or other school settings.
create function schools_private.teacher_paper_branding(p_school_id uuid) returns jsonb
language sql stable set search_path='' as $$
 select jsonb_build_object('logo',coalesce((
  select l.logo from schools_private.paper_letterheads l where l.school_id=p_school_id
 ),''))
$$;
revoke all on function schools_private.teacher_paper_branding(uuid) from public,anon,authenticated,service_role;

create function public.schools_teacher_paper_context(p_school_id uuid) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare actor uuid:=auth.uid();
begin
 if actor is null or not coalesce(schools_private.has_role(p_school_id,array['teacher']::public.school_role[]),false)
   or not coalesce(schools_private.teacher_action_allowed(p_school_id,'create_paper'),false) then
  raise exception 'Teacher paper access is not available' using errcode='42501';
 end if;
 return (
  with available as (
   select * from schools_private.teacher_paper_links(p_school_id,actor)
  ), classes as (
   select a.class_name,jsonb_agg(a.subject_id order by a.subject_id) subject_ids
   from available a group by a.class_name
  ), subjects as (
   select distinct a.subject_id id,a.subject_name name from available a
  )
  select jsonb_build_object('school_name',s.name,'time_zone',schools_private.planning_zone(p_school_id),
    'subjects',coalesce((select jsonb_agg(to_jsonb(v) order by lower(v.name),v.name,v.id) from subjects v),'[]'::jsonb),
    'class_names',coalesce((select jsonb_agg(c.class_name order by lower(c.class_name),c.class_name) from classes c),'[]'::jsonb),
    'class_subjects',coalesce((select jsonb_agg(to_jsonb(c) order by lower(c.class_name),c.class_name) from classes c),'[]'::jsonb),
    'letterhead',schools_private.teacher_paper_branding(p_school_id))
  from public.schools s where s.id=p_school_id
 );
end $$;
revoke all on function public.schools_teacher_paper_context(uuid) from public,anon,authenticated,service_role;
grant execute on function public.schools_teacher_paper_context(uuid) to authenticated;

create or replace function public.schools_paper_drafts(p_school_id uuid,p_action text,p_id uuid default null,p_title text default null,
 p_document jsonb default null,p_updated_at timestamptz default null)
returns jsonb language plpgsql security definer set search_path='' as $$
declare
 actor uuid:=auth.uid();
 saved schools_private.paper_drafts%rowtype;
 clean_title text:=btrim(p_title);
 draft_document jsonb:=p_document;
 owner_access boolean:=false;
 teacher_access boolean:=false;
 class_value text;
 subject_value text;
begin
 if actor is null then raise exception 'Paper access is not available' using errcode='42501'; end if;
 owner_access:=coalesce(schools_private.has_role(p_school_id,array['owner']::public.school_role[]),false);
 if not owner_access and coalesce(schools_private.has_role(p_school_id,array['teacher']::public.school_role[]),false) then
  if p_action in ('save','delete') then
   teacher_access:=coalesce(schools_private.lock_teacher_action_allowed(p_school_id,'create_paper'),false);
  else
   teacher_access:=coalesce(schools_private.teacher_action_allowed(p_school_id,'create_paper'),false);
  end if;
 end if;
 if not (owner_access or teacher_access) then raise exception 'Paper access is not available' using errcode='42501'; end if;

 if p_action='list' then
  return (select coalesce(jsonb_agg(to_jsonb(p) order by p.updated_at desc,p.id),'[]'::jsonb) from (
    select d.id,d.title,d.updated_at from schools_private.paper_drafts d
    where d.school_id=p_school_id and d.created_by=actor and (owner_access or d.teacher_authored)
    order by d.updated_at desc,d.id limit 250
  ) p);
 elsif p_action='read' then
  select d.* into saved from schools_private.paper_drafts d
   where d.id=p_id and d.school_id=p_school_id and d.created_by=actor and (owner_access or d.teacher_authored);
  if not found then raise exception 'Draft not available' using errcode='42501';end if;
 elsif p_action='save' then
  if clean_title is null or char_length(clean_title) not between 1 and 140 or jsonb_typeof(p_document) is distinct from 'object'
    or p_document->'version' is distinct from '1'::jsonb or octet_length(p_document::text)>262144 then
   raise exception 'Invalid paper title or document' using errcode='22023';
  end if;
  if teacher_access then
   if (p_document ? 'className' and jsonb_typeof(p_document->'className') is distinct from 'string')
    or (p_document ? 'subject' and jsonb_typeof(p_document->'subject') is distinct from 'string') then
    raise exception 'Invalid paper class or subject' using errcode='22023';
   end if;
   class_value:=coalesce(p_document->>'className','');subject_value:=coalesce(p_document->>'subject','');
   if (class_value<>'' or subject_value<>'') and not exists (
    select 1 from schools_private.teacher_paper_links(p_school_id,actor) v
    where (class_value='' or v.class_name=class_value) and (subject_value='' or v.subject_id::text=subject_value)
   ) then raise exception 'Choose a linked class and subject' using errcode='42501'; end if;
   draft_document:=jsonb_set(p_document,'{letterhead}',schools_private.teacher_paper_branding(p_school_id));
   if octet_length(draft_document::text)>262144 then raise exception 'Paper document is too large' using errcode='22023'; end if;
  end if;
  if p_id is null then
   if p_updated_at is not null then raise exception 'Invalid draft revision' using errcode='22023';end if;
   insert into schools_private.paper_drafts(school_id,created_by,title,document,teacher_authored)
   values(p_school_id,actor,clean_title,draft_document,teacher_access) returning * into saved;
  else
   update schools_private.paper_drafts d set title=clean_title, document=draft_document,
    updated_at=greatest(clock_timestamp(),d.updated_at+interval '1 microsecond')
   where d.id=p_id and d.school_id=p_school_id and d.created_by=actor and (owner_access or d.teacher_authored)
     and d.updated_at=p_updated_at
   returning * into saved;
   if not found then raise exception 'Draft changed or is unavailable' using errcode='40001';end if;
  end if;
 elsif p_action='delete' and teacher_access then
  if p_id is null or p_updated_at is null then raise exception 'Invalid draft revision' using errcode='22023'; end if;
  delete from schools_private.paper_drafts d
   where d.id=p_id and d.school_id=p_school_id and d.created_by=actor and d.teacher_authored and d.updated_at=p_updated_at;
  if not found then raise exception 'Draft changed or is unavailable' using errcode='40001';end if;
  return jsonb_build_object('deleted',true);
 else
  raise exception 'Unsupported draft action' using errcode='22023';
 end if;
 if teacher_access then
  saved.document:=jsonb_set(saved.document,'{letterhead}',schools_private.teacher_paper_branding(p_school_id));
  -- Do not offer stale catalogue choices when this author has since changed class/subject.
  class_value:=coalesce(saved.document->>'className','');
  subject_value:=coalesce(saved.document->>'subject','');
  if class_value<>'' and not exists (
   select 1 from schools_private.teacher_paper_links(p_school_id,actor) v where v.class_name=class_value
  ) then
   class_value:='';saved.document:=jsonb_set(saved.document,'{className}','""'::jsonb);
  end if;
  if subject_value<>'' and not exists (
   select 1 from schools_private.teacher_paper_links(p_school_id,actor) v
   where (class_value='' or v.class_name=class_value) and v.subject_id::text=subject_value
  ) then saved.document:=jsonb_set(saved.document,'{subject}','""'::jsonb); end if;
 end if;
 return jsonb_build_object('id',saved.id,'title',saved.title,'document',saved.document,'updated_at',saved.updated_at);
end $$;
revoke all on function public.schools_paper_drafts(uuid,text,uuid,text,jsonb,timestamptz) from public,anon,authenticated,service_role;
grant execute on function public.schools_paper_drafts(uuid,text,uuid,text,jsonb,timestamptz) to authenticated;
notify pgrst,'reload schema';
commit;
