begin;

-- Separate, private bucket. Unrelated policy files and gates are not modified.
insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
values('schools-admission-result-cards','schools-admission-result-cards',false,5242880,array['application/pdf'])
on conflict(id) do update set public=false,file_size_limit=5242880,allowed_mime_types=array['application/pdf'];
-- Prevent broad existing object policies granting direct browser access.
create policy schools_result_cards_no_browser_access on storage.objects
as restrictive for all to anon,authenticated
using (bucket_id <> 'schools-admission-result-cards')
with check (bucket_id <> 'schools-admission-result-cards');

create table schools_private.result_card_pilot_branches(
 school_id uuid not null,
 branch_id uuid not null,
 enabled boolean not null default false,
 primary key(school_id,branch_id),
 foreign key(school_id,branch_id) references public.school_branches(school_id,id)
);
create table schools_private.admission_result_cards(
 school_id uuid not null,
 application_id uuid not null,
 branch_id uuid not null,
 object_id uuid not null default gen_random_uuid() unique,
 actor_id uuid not null,
 state text not null default 'uploading' check(state in ('uploading','stored')),
 file_bytes integer not null check(file_bytes between 12 and 5242880),
 sha256 text not null check(sha256~'^[0-9a-f]{64}$'),
 created_at timestamptz not null default now(),
 stored_at timestamptz,
 primary key(school_id,application_id),
 foreign key(school_id,application_id) references public.school_admissions(school_id,id),
 foreign key(school_id,branch_id) references public.school_branches(school_id,id)
);
alter table schools_private.result_card_pilot_branches enable row level security;
alter table schools_private.admission_result_cards enable row level security;
revoke all on schools_private.result_card_pilot_branches,schools_private.admission_result_cards
from public,anon,authenticated,service_role;

create function schools_private.result_card_gate(t uuid,a uuid,p_action text)
returns jsonb language plpgsql security definer set search_path='' as $f$
declare item record;
begin
 if (select auth.jwt()->>'aal') is distinct from 'aal2'
  or not coalesce(schools_private.has_role(t,array['owner']::public.school_role[]),false)
  or p_action is null or p_action not in ('status','upload','download') then
   raise exception 'Result card unavailable' using errcode='42501';
 end if;
 select a0.branch_id,coalesce(pb.enabled,false) as enabled into item from public.school_admissions a0
 join public.school_branches b on b.school_id=a0.school_id and b.id=a0.branch_id
 left join schools_private.result_card_pilot_branches pb on pb.school_id=a0.school_id and pb.branch_id=a0.branch_id
 where a0.school_id=t and a0.id=a;
 if not found then raise exception 'Result card unavailable' using errcode='42501'; end if;
 if p_action='status' then
   return jsonb_build_object('enabled',item.enabled,'stored',item.enabled and exists(
     select 1 from schools_private.admission_result_cards x
     where x.school_id=t and x.application_id=a and x.branch_id=item.branch_id and x.state='stored'
   ));
 end if;
 if not item.enabled then raise exception 'Result card unavailable' using errcode='42501'; end if;
 return jsonb_build_object('authorized',true,'actor_id',auth.uid(),'branch_id',item.branch_id);
end
$f$;

-- Only the Edge service may reserve; it first obtains AAL2 authorization using the caller's JWT.
create function schools_private.reserve_result_card(t uuid,a uuid,u uuid,expected_branch uuid,bytes integer,hash text)
returns jsonb language plpgsql security definer set search_path='' as $f$
declare b uuid; object_id uuid;
begin
 if u is null or bytes not between 12 and 5242880 or hash is null or hash!~'^[0-9a-f]{64}$' then
   raise exception 'Invalid result card' using errcode='22023';
 end if;
 select a0.branch_id into b from public.school_admissions a0
 join public.schools s on s.id=a0.school_id and s.status='active'
 join schools_private.result_card_pilot_branches pb on pb.school_id=a0.school_id and pb.branch_id=a0.branch_id and pb.enabled
 join public.school_memberships m on m.school_id=a0.school_id and m.user_id=u and m.role='owner' and m.active
 where a0.school_id=t and a0.id=a and a0.branch_id=expected_branch for share of a0,s,pb,m;
 if not found then raise exception 'Result card unavailable' using errcode='42501'; end if;
 insert into schools_private.admission_result_cards as x(school_id,application_id,branch_id,actor_id,file_bytes,sha256)
 values(t,a,b,u,bytes,hash) on conflict(school_id,application_id) do nothing returning x.object_id into object_id;
 if object_id is null then return jsonb_build_object('code','exists'); end if;
 insert into schools_private.audit_log(school_id,actor_id,action,target_id) values(t,u,'admission.result_card.reserved',a);
 return jsonb_build_object('code','reserved','object_id',object_id);
end
$f$;

create function schools_private.finish_result_card(t uuid,a uuid,u uuid,obj uuid)
returns boolean language plpgsql security definer set search_path='' as $f$
declare x schools_private.admission_result_cards;
begin
 select x0.* into x from schools_private.admission_result_cards x0
 join public.school_admissions a0 on a0.school_id=x0.school_id and a0.id=x0.application_id and a0.branch_id=x0.branch_id
 join public.schools s on s.id=x0.school_id and s.status='active'
 join schools_private.result_card_pilot_branches pb on pb.school_id=x0.school_id and pb.branch_id=x0.branch_id and pb.enabled
 join public.school_memberships m on m.school_id=x0.school_id and m.user_id=u and m.role='owner' and m.active
 where x0.school_id=t and x0.application_id=a and x0.actor_id=u and x0.object_id=obj and x0.state='uploading'
 for update of x0 for share of a0,s,pb,m;
 if not found or not exists(select 1 from storage.objects o
   where o.bucket_id='schools-admission-result-cards' and o.name=t::text||'/'||obj::text||'.pdf'
     and o.metadata->>'mimetype'='application/pdf' and o.metadata->>'size'=x.file_bytes::text) then return false; end if;
 update schools_private.admission_result_cards set state='stored',stored_at=now() where school_id=t and application_id=a;
 insert into schools_private.audit_log(school_id,actor_id,action,target_id) values(t,u,'admission.result_card.stored',a);
 return true;
end
$f$;

create function schools_private.result_card_download_meta(t uuid,a uuid,u uuid)
returns jsonb language plpgsql security definer set search_path='' as $f$
declare item record;
begin
 select x.object_id,x.file_bytes,x.sha256 into item from schools_private.admission_result_cards x
 join public.school_admissions a0 on a0.school_id=x.school_id and a0.id=x.application_id and a0.branch_id=x.branch_id
 join public.schools s on s.id=x.school_id and s.status='active'
 join schools_private.result_card_pilot_branches pb on pb.school_id=x.school_id and pb.branch_id=x.branch_id and pb.enabled
 join public.school_memberships m on m.school_id=x.school_id and m.user_id=u and m.role='owner' and m.active
 where x.school_id=t and x.application_id=a and x.state='stored' for share of x,a0,s,pb,m;
 if not found then return null; end if;
 insert into schools_private.audit_log(school_id,actor_id,action,target_id) values(t,u,'admission.result_card.download_requested',a);
 return to_jsonb(item);
end
$f$;

create function public.schools_result_card_gate(p_school_id uuid,p_application_id uuid,p_action text)
returns jsonb language sql security invoker set search_path='' as $f$
select schools_private.result_card_gate(p_school_id,p_application_id,p_action)
$f$;
create function public.schools_result_card_reserve(p_school_id uuid,p_application_id uuid,p_actor_id uuid,p_branch_id uuid,p_bytes integer,p_sha256 text)
returns jsonb language sql security invoker set search_path='' as $f$
select schools_private.reserve_result_card(p_school_id,p_application_id,p_actor_id,p_branch_id,p_bytes,p_sha256)
$f$;
create function public.schools_result_card_finish(p_school_id uuid,p_application_id uuid,p_actor_id uuid,p_object_id uuid)
returns boolean language sql security invoker set search_path='' as $f$
select schools_private.finish_result_card(p_school_id,p_application_id,p_actor_id,p_object_id)
$f$;
create function public.schools_result_card_download_meta(p_school_id uuid,p_application_id uuid,p_actor_id uuid)
returns jsonb language sql security invoker set search_path='' as $f$
select schools_private.result_card_download_meta(p_school_id,p_application_id,p_actor_id)
$f$;
revoke all on function public.schools_result_card_gate(uuid,uuid,text),schools_private.result_card_gate(uuid,uuid,text),
 public.schools_result_card_reserve(uuid,uuid,uuid,uuid,integer,text),schools_private.reserve_result_card(uuid,uuid,uuid,uuid,integer,text),
 public.schools_result_card_finish(uuid,uuid,uuid,uuid),schools_private.finish_result_card(uuid,uuid,uuid,uuid),
 public.schools_result_card_download_meta(uuid,uuid,uuid),schools_private.result_card_download_meta(uuid,uuid,uuid)
from public,anon,authenticated,service_role;
grant execute on function public.schools_result_card_gate(uuid,uuid,text),schools_private.result_card_gate(uuid,uuid,text) to authenticated;
grant execute on function public.schools_result_card_reserve(uuid,uuid,uuid,uuid,integer,text),schools_private.reserve_result_card(uuid,uuid,uuid,uuid,integer,text),
 public.schools_result_card_finish(uuid,uuid,uuid,uuid),schools_private.finish_result_card(uuid,uuid,uuid,uuid),
 public.schools_result_card_download_meta(uuid,uuid,uuid),schools_private.result_card_download_meta(uuid,uuid,uuid) to service_role;

commit;
