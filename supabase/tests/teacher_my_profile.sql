do $$
declare t uuid:=gen_random_uuid(); other uuid:=gen_random_uuid(); a uuid:=gen_random_uuid(); b uuid:=gen_random_uuid();
 owner_id uuid:=gen_random_uuid(); disabled uuid:=gen_random_uuid(); deleted uuid:=gen_random_uuid(); student_id uuid:=gen_random_uuid(); cl uuid:=gen_random_uuid(); maths uuid:=gen_random_uuid(); history uuid:=gen_random_uuid(); j jsonb;
begin
 insert into auth.users(id,email) values(a,'a@example.test'),(b,'b@example.test'),(owner_id,'owner@example.test'),
  (disabled,'disabled@example.test'),(deleted,'deleted@example.test'),(student_id,'pupil@example.test');
 update auth.users set deleted_at=now() where id=deleted;
 insert into public.school_memberships values(t,a,'teacher',true),(other,a,'teacher',true),(t,b,'teacher',true),
  (t,owner_id,'owner',true),(t,disabled,'teacher',false),(t,deleted,'teacher',true),(t,student_id,'student',true);
 insert into public.school_subjects values(t,maths,'Mathematics'),(t,history,'History'),(other,maths,'Private school subject');
 insert into public.school_classes values(t,cl,'Grade 8'),(other,cl,'Other school class');
 insert into public.school_teacher_subjects values(t,cl,a,maths),(t,cl,b,history),(other,cl,a,maths);
 insert into public.school_staff_directory values(t,a,'teacher','Official A','Existing department');
 if has_function_privilege('anon','public.schools_my_teacher_profile(uuid)','EXECUTE')
  or has_function_privilege('anon','public.schools_save_my_teacher_profile(uuid,text,text,text)','EXECUTE')
  or has_table_privilege('authenticated','schools_private.teacher_self_profiles','SELECT')
  or has_table_privilege('authenticated','schools_private.teacher_self_profiles','UPDATE') then
  raise exception 'Profile grants are too broad';
 end if;
 set local role authenticated;
 perform set_config('request.jwt.claim.sub',a::text,true);
 j:=public.schools_my_teacher_profile(t);
 if j->>'login_email' is distinct from 'a@example.test' or j->>'role' is distinct from 'teacher'
  or j->>'official_display_name' is distinct from 'Official A' or j->>'preferred_name' is not null then
   raise exception 'Initial profile incorrect %',j;
 end if;
 if jsonb_array_length(j->'subjects') is distinct from 1 or j#>>'{subjects,0,subject_name}' is distinct from 'Mathematics'
  or j#>>'{subjects,0,class_name}' is distinct from 'Grade 8' then raise exception 'Incorrect teacher subjects';end if;
 if public.schools_my_teacher_profile(other)#>>'{subjects,0,subject_name}' is distinct from 'Private school subject' then raise exception 'Cross-school link';end if;
 j:=public.schools_save_my_teacher_profile(t,' Ms A ',' +44 20 1234 5678 ',E' Bio line 1\r\nline 2 ');
 if j->>'login_email' is distinct from 'a@example.test' or j->>'role' is distinct from 'teacher'
  or j->>'official_display_name' is distinct from 'Official A' or j->>'preferred_name' is distinct from 'Ms A'
  or j->>'contact_phone' is distinct from '+44 20 1234 5678' or j->>'bio' is distinct from E'Bio line 1\nline 2' then
   raise exception 'Profile save did not return saved values and unchanged identity %',j;
 end if;
 if public.schools_my_teacher_profile(other)->>'contact_phone' is not null then raise exception 'Cross-school leak';end if;
 j:=public.schools_save_my_teacher_profile(other,'School B name',null,null);
 if public.schools_my_teacher_profile(t)->>'preferred_name' is distinct from 'Ms A' then raise exception 'Cross-school write';end if;
 begin perform public.schools_save_my_teacher_profile(t,'okay','(000)',null);raise exception 'Short phone accepted';exception when invalid_parameter_value then null;end;
 begin perform public.schools_save_my_teacher_profile(t,repeat('x',101),null,null);raise exception 'Long name accepted';exception when invalid_parameter_value then null;end;
 begin perform public.schools_save_my_teacher_profile(t,null,null,chr(1));raise exception 'Bio control character accepted';exception when invalid_parameter_value then null;end;
 perform set_config('request.jwt.claim.sub',b::text,true);
 if public.schools_my_teacher_profile(t)->>'contact_phone' is not null then raise exception 'Peer private contact exposed';end if;
 begin perform public.schools_save_my_teacher_profile(other,'wrong',null,null);raise exception 'No membership write';exception when insufficient_privilege then null;end;
 perform set_config('request.jwt.claim.sub',owner_id::text,true);
 begin perform public.schools_my_teacher_profile(t);raise exception 'Owner can read private teacher profiles';exception when insufficient_privilege then null;end;
 perform set_config('request.jwt.claim.sub',disabled::text,true);
 begin perform public.schools_save_my_teacher_profile(t,'wrong',null,null);raise exception 'Inactive staff write';exception when insufficient_privilege then null;end;
 perform set_config('request.jwt.claim.sub',deleted::text,true);
 begin perform public.schools_save_my_teacher_profile(t,'wrong',null,null);raise exception 'Deleted account write';exception when insufficient_privilege then null;end;
 perform set_config('request.jwt.claim.sub',student_id::text,true);
 begin perform public.schools_my_teacher_profile(t);raise exception 'Student access';exception when insufficient_privilege then null;end;
 perform set_config('request.jwt.claim.sub',a::text,true);
 j:=public.schools_save_my_teacher_profile(t,' ',' ',null);
 if j->>'preferred_name' is not null or j->>'contact_phone' is not null or j->>'bio' is not null
 or j->>'official_display_name' is distinct from 'Official A' then raise exception 'Clear altered HR identity or left details';end if;
 j:=public.schools_save_my_teacher_profile_v2(t,'Teacher A',null,null,'  B.Ed. ',0,'English, Urdu');
 if j->>'qualifications' is distinct from 'B.Ed.' or j->>'experience_years' is distinct from '0'
  or j->>'languages' is distinct from 'English, Urdu' then raise exception 'Professional profile not saved';end if;
 j:=public.schools_save_my_teacher_profile(t,null,null,null);
 if j->>'qualifications' is distinct from 'B.Ed.' then raise exception 'Legacy clear erased professional fields';end if;
 if public.schools_my_teacher_profile(other)->>'qualifications' is not null then raise exception 'Cross-school professional leak';end if;
 begin perform public.schools_save_my_teacher_profile_v2(t,null,null,null,null,101,null);raise exception 'Invalid experience accepted';exception when invalid_parameter_value then null;end;
 perform set_config('request.jwt.claim.sub',student_id::text,true);
 begin perform public.schools_save_my_teacher_profile_v2(t,null,null,null,'Disallowed',2,null);raise exception 'Student write';exception when insufficient_privilege then null;end;
 perform set_config('request.jwt.claim.sub',a::text,true);
 j:=public.schools_save_my_teacher_profile_v2(t,null,null,null,null,null,null);
 if j->>'qualifications' is not null or j->>'experience_years' is not null or j->>'languages' is not null then raise exception 'Optional professional clear failed';end if;
 if has_function_privilege('anon','public.schools_save_my_teacher_profile_v2(uuid,text,text,text,text,integer,text)','EXECUTE') then raise exception 'Anon execution is permitted';end if;
 reset role;
 if not exists(select from public.school_staff_directory d where d.school_id=t and d.user_id=a and d.display_name='Official A'
  and d.department='Existing department') then raise exception 'HR record changed';end if;
end $$;
