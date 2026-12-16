begin;
alter table schools_private.onboarding_invites
 drop constraint onboarding_invites_kind_check,
 drop constraint onboarding_invites_check,
 add constraint onboarding_invites_kind_check check(kind in ('staff','student','guardian')),
 add constraint onboarding_invites_check check (
   (kind='student' and student_id is not null and role='student') or
   (kind='guardian' and student_id is not null and role='parent') or
   (kind='staff' and student_id is null and role in ('principal','vice_principal','administrator','receptionist','accountant','hr_manager','teacher','librarian','transport_manager','driver','exam_officer','support_staff','nurse')));

create or replace function schools_private.onboarding_reserve(p_actor_id uuid,p_school_id uuid,p_kind text,p_email text,
 p_role public.school_role,p_student_id uuid)
returns jsonb language plpgsql security definer set search_path='' as $f$
declare em text:=lower(btrim(p_email)); dest uuid; aid uuid; mail_kind text;
begin
 if em is null or char_length(em)>254 or em!~'^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$'
    or em~'[[:cntrl:]]' or p_kind is null or p_kind not in ('staff','student','guardian')
    or (p_kind='staff' and (p_student_id is not null or p_role is null or p_role not in
      ('principal','vice_principal','administrator','receptionist','accountant','hr_manager','teacher','librarian','transport_manager','driver','exam_officer','support_staff','nurse')))
    or (p_kind='student' and (p_student_id is null or p_role is distinct from 'student'))
    or (p_kind='guardian' and (p_student_id is null or p_role is distinct from 'parent')) then
   return jsonb_build_object('code','invalid_request');
 end if;
 perform 1 from public.schools where id=p_school_id and status='active' for update;
 if not found then return jsonb_build_object('code','not_authorized'); end if;
 perform 1 from public.school_memberships where school_id=p_school_id and user_id=p_actor_id and role='owner' and active for share;
 if not found then return jsonb_build_object('code','not_authorized'); end if;
 if p_kind='student' then
   perform 1 from public.school_students s join schools_private.student_contact_details c
     on c.school_id=s.school_id and c.student_id=s.id
   where s.school_id=p_school_id and s.id=p_student_id and s.user_id is null and lower(btrim(c.contact_email))=em
   for share of s,c;
   if not found then return jsonb_build_object('code','invalid_request'); end if;
 end if;
 if p_kind='guardian' then
   perform 1 from public.school_students s
   where s.school_id=p_school_id and s.id=p_student_id
   and not exists(select from auth.users u where u.id=s.user_id and lower(btrim(u.email))=em) for share of s;
   if not found then return jsonb_build_object('code','invalid_request'); end if;
   if exists(select from schools_private.guardians g join auth.users u on u.id=g.guardian_user_id
    where g.school_id=p_school_id and g.student_id=p_student_id and lower(btrim(u.email))=em) then
     return jsonb_build_object('code','guardian_already_linked');
   end if;
 end if;
 if (select count(*) from schools_private.onboarding_invites where school_id=p_school_id and created_at>now()-interval '1 hour')>=20 then
   return jsonb_build_object('code','invite_in_progress');
 end if;
 update schools_private.onboarding_invites set email=null where school_id=p_school_id and expires_at<=now() and email is not null;
 if exists(select 1 from schools_private.onboarding_invites i where i.school_id=p_school_id
   and (case when p_kind='guardian' then i.email=em and i.kind='guardian' and i.student_id=p_student_id
         else i.kind<>'guardian' and (i.email=em or (p_student_id is not null and i.student_id=p_student_id)) end)
   and i.expires_at>now()
   and i.state in ('reserved','sent','review')) then
   return jsonb_build_object('code','invite_in_progress');
 end if;
 if (select count(*) from auth.users u where lower(btrim(u.email))=em)>1 then
   return jsonb_build_object('code','invite_needs_review');
 end if;
 select u.id into dest from auth.users u where lower(btrim(u.email))=em;
 mail_kind:=case when dest is null then 'new' else 'existing' end;
 insert into schools_private.onboarding_invites(school_id,actor_id,auth_user_id,email,kind,role,student_id)
 values(p_school_id,p_actor_id,dest,em,p_kind,p_role,p_student_id) returning id into aid;
 insert into schools_private.audit_log(school_id,actor_id,action,target_id) values(p_school_id,p_actor_id,'onboarding_invite.prepared',aid);
 return jsonb_build_object('code','reserved','invite_id',aid,'mail_kind',mail_kind);
end
$f$;

create or replace function schools_private.accept_onboarding_invite(p_invite_id uuid)
returns jsonb language plpgsql security definer set search_path='' as $f$
declare caller uuid:=auth.uid(); school uuid; i schools_private.onboarding_invites; em text; cur_time timestamptz:=now(); existing_active boolean;
begin
 if caller is null then raise exception 'Invitation unavailable' using errcode='42501'; end if;
 select lower(btrim(u.email)) into em from auth.users u where u.id=caller and u.email_confirmed_at is not null for share;
 if em is null then raise exception 'Invitation unavailable' using errcode='42501'; end if;
 select school_id into school from schools_private.onboarding_invites where id=p_invite_id and auth_user_id=caller;
 perform 1 from public.schools where id=school and status='active' for share;
 if not found then raise exception 'Invitation unavailable' using errcode='42501'; end if;
 select * into i from schools_private.onboarding_invites where id=p_invite_id and school_id=school and auth_user_id=caller for update;
 if not found or i.state<>'sent' or i.expires_at<=cur_time or i.email is distinct from em then
  raise exception 'Invitation unavailable' using errcode='42501';
 end if;
 perform 1 from public.school_memberships where school_id=i.school_id and user_id=i.actor_id and role='owner' and active for share;
 if not found then raise exception 'Invitation unavailable' using errcode='42501'; end if;
 if i.kind='student' then
   perform 1 from public.school_students s join schools_private.student_contact_details c
     on c.school_id=s.school_id and c.student_id=s.id
   where s.school_id=i.school_id and s.id=i.student_id and (s.user_id is null or s.user_id=caller)
     and lower(btrim(c.contact_email))=em for update of s for share of c;
   if not found or exists(select 1 from public.school_students s where s.school_id=i.school_id and s.user_id=caller and s.id<>i.student_id) then
     raise exception 'Invitation unavailable' using errcode='42501';
   end if;
   update public.school_students s set user_id=caller where s.school_id=i.school_id and s.id=i.student_id and s.user_id is null;
 end if;
 insert into public.school_memberships(school_id,user_id,role,active) values(i.school_id,caller,i.role,true)
 on conflict(school_id,user_id,role) do nothing;
 if not found then
   select active into existing_active from public.school_memberships where school_id=i.school_id and user_id=caller and role=i.role for share;
   if not coalesce(existing_active,false) then raise exception 'Invitation unavailable' using errcode='42501'; end if;
 end if;
 if i.kind='guardian' then
   perform 1 from public.school_students s where s.school_id=i.school_id and s.id=i.student_id
    and s.user_id is distinct from caller for share;
   if not found then raise exception 'Invitation unavailable' using errcode='42501'; end if;
   insert into schools_private.guardians(school_id,student_id,guardian_user_id,verified_at)
    values(i.school_id,i.student_id,caller,cur_time)
    on conflict(school_id,guardian_user_id,student_id) do nothing;
 end if;
 update schools_private.onboarding_invites set state='accepted',accepted_at=cur_time,email=null where id=i.id;
 perform schools_private.log_write(i.school_id,'onboarding_invite.accepted',i.id);
 return jsonb_build_object('school_id',i.school_id,'role',i.role,'accepted_at',cur_time);
end
$f$;


create function schools_private.guardian_access_summary(p_school_id uuid,p_student_id uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
 if not schools_private.student_profile_staff(p_school_id)
 or not exists(select from public.school_students s where s.school_id=p_school_id and s.id=p_student_id) then
  raise exception 'Guardian access unavailable' using errcode='42501';
 end if;
 return jsonb_build_object('guardians',coalesce((
  select jsonb_agg(jsonb_build_object('id',g.guardian_user_id,'email',u.email,'active',coalesce(m.active,false)) order by u.email,g.guardian_user_id)
   from schools_private.guardians g join auth.users u on u.id=g.guardian_user_id
   left join public.school_memberships m on m.school_id=g.school_id and m.user_id=g.guardian_user_id and m.role='parent'
   where g.school_id=p_school_id and g.student_id=p_student_id),'[]'::jsonb),
  'pending',(select count(*) from schools_private.onboarding_invites i where i.school_id=p_school_id and i.student_id=p_student_id
    and i.kind='guardian' and i.expires_at>now() and i.state in ('reserved','sent','review')));
end $$;
revoke all on function schools_private.guardian_access_summary(uuid,uuid) from public,anon,authenticated;
grant execute on function schools_private.guardian_access_summary(uuid,uuid) to authenticated;
create function public.schools_guardian_access_summary(p_school_id uuid,p_student_id uuid)
returns jsonb language sql stable security invoker set search_path='' as $$
 select schools_private.guardian_access_summary(p_school_id,p_student_id)
$$;
revoke all on function public.schools_guardian_access_summary(uuid,uuid) from public,anon,authenticated;
grant execute on function public.schools_guardian_access_summary(uuid,uuid) to authenticated;

-- Student links are no longer assignable by hand. The existing, verified student invitation remains available.
revoke execute on function public.schools_set_student_account(uuid,uuid,uuid,boolean) from public,anon,authenticated;
revoke execute on function schools_private.set_student_account(uuid,uuid,uuid,boolean) from public,anon,authenticated;
create or replace function schools_private.set_guardian_link(p_school_id uuid,p_student_id uuid,p_user_id uuid,p_active boolean) returns void
language plpgsql volatile security definer set search_path='' as $$
begin
 if p_active is distinct from false then raise exception 'Guardians must accept a verified email invitation.' using errcode='42501';end if;
 if not schools_private.student_profile_staff(p_school_id) then raise exception 'Guardian access unavailable' using errcode='42501';end if;
 perform schools_private.require_link_actor(p_school_id,p_user_id,'parent',p_active);
 if not exists(select 1 from public.school_students where school_id=p_school_id and id=p_student_id) then raise exception 'Student not available'; end if;
if p_active then
 insert into schools_private.guardians(school_id,student_id,guardian_user_id,verified_at) values(p_school_id,p_student_id,p_user_id,now()) on conflict do nothing;
else
 delete from schools_private.guardians where school_id=p_school_id and student_id=p_student_id and guardian_user_id=p_user_id;
end if;
 if not found then raise exception 'Link unchanged or not available'; end if;
 insert into schools_private.audit_log(school_id,actor_id,action,target_id,subject_user_id)
 values(p_school_id,auth.uid(),'set_guardian_link.'||case when p_active then 'link' else 'unlink' end,p_student_id,p_user_id);
end;
$$;

commit;
