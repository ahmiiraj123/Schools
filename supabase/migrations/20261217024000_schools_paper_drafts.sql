begin;
-- Exam questions are private author drafts, never published course or Exam records.
create table schools_private.paper_drafts(
 id uuid primary key default gen_random_uuid(),
 school_id uuid not null references public.schools(id) on delete cascade,
 created_by uuid not null references auth.users(id) on delete cascade,
 title text not null check(char_length(title) between 1 and 140),
 document jsonb not null check(jsonb_typeof(document)='object' and document->'version'='1'::jsonb and octet_length(document::text)<=262144),
 updated_at timestamptz not null default clock_timestamp()
);
alter table schools_private.paper_drafts enable row level security;
revoke all on schools_private.paper_drafts from public,anon,authenticated;
create index paper_drafts_owner_updates on schools_private.paper_drafts(school_id,created_by,updated_at desc,id);
create function public.schools_paper_drafts(p_school_id uuid,p_action text,p_id uuid default null,p_title text default null,
 p_document jsonb default null,p_updated_at timestamptz default null)
returns jsonb language plpgsql security definer set search_path='' as $$
declare actor uuid:=auth.uid(); saved schools_private.paper_drafts%rowtype; clean_title text:=btrim(p_title);
begin
 if actor is null or not coalesce(schools_private.has_role(p_school_id,array['owner']::public.school_role[]),false) then
  raise exception 'Owner paper access required' using errcode='42501';
 end if;
 if p_action='list' then
  return (select coalesce(jsonb_agg(to_jsonb(p) order by p.updated_at desc,p.id),'[]'::jsonb) from (
    select d.id,d.title,d.updated_at from schools_private.paper_drafts d
    where d.school_id=p_school_id and d.created_by=actor order by d.updated_at desc,d.id limit 250
  ) p);
 elsif p_action='read' then
  select d.* into saved from schools_private.paper_drafts d where d.id=p_id and d.school_id=p_school_id and d.created_by=actor;
  if not found then raise exception 'Draft not available' using errcode='42501';end if;
 elsif p_action='save' then
  if clean_title is null or char_length(clean_title) not between 1 and 140 or jsonb_typeof(p_document) is distinct from 'object'
    or p_document->'version' is distinct from '1'::jsonb or octet_length(p_document::text)>262144 then
   raise exception 'Invalid paper title or document' using errcode='22023';
  end if;
  if p_id is null then
   if p_updated_at is not null then raise exception 'Invalid draft revision' using errcode='22023';end if;
   insert into schools_private.paper_drafts(school_id,created_by,title,document) values(p_school_id,actor,clean_title,p_document)
   returning * into saved;
  else
   update schools_private.paper_drafts d set title=clean_title, document=p_document,
    updated_at=greatest(clock_timestamp(),d.updated_at+interval '1 microsecond')
   where d.id=p_id and d.school_id=p_school_id and d.created_by=actor and d.updated_at=p_updated_at
   returning * into saved;
   if not found then raise exception 'Draft changed or is unavailable' using errcode='40001';end if;
  end if;
 else
  raise exception 'Unsupported draft action' using errcode='22023';
 end if;
 return jsonb_build_object('id',saved.id,'title',saved.title,'document',saved.document,'updated_at',saved.updated_at);
end $$;
revoke all on function public.schools_paper_drafts(uuid,text,uuid,text,jsonb,timestamptz) from public,anon,authenticated;
grant execute on function public.schools_paper_drafts(uuid,text,uuid,text,jsonb,timestamptz) to authenticated;
notify pgrst,'reload schema';
commit;
