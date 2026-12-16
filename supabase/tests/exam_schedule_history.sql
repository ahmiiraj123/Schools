reset role;
insert into public.school_exams(school_id,id,class_id,subject_id,name,scheduled_at,schedule_published_at,published) values
 ('10000000-0000-4000-8000-000000000001','70000000-0000-4000-8000-000000000098','20000000-0000-4000-8000-000000000001','50000000-0000-4000-8000-000000000001','Historical published dates',now()-interval '30 days',now()-interval '31 days',false);
set role authenticated;
select set_config('qa.role','student',false);
do $$
declare t uuid:='10000000-0000-4000-8000-000000000001'; b uuid:='40000000-0000-4000-8000-000000000001'; historical jsonb; q jsonb;
begin
 historical:=public.schools_exam_feed(t,b,'history',51,0);
 if not exists(select from jsonb_array_elements(historical) e where e->>'name'='Historical published dates')
 or exists(select from jsonb_array_elements(historical) e where e->>'name'='Unannounced final') then
  raise exception 'History must show published dates only: %',historical;end if;
 q:=public.schools_exam_feed(t,b,'history',1,0);
 if jsonb_array_length(q)<>1
  or exists(select from jsonb_array_elements(public.schools_exam_feed(t,b,'history',51,1)) e where e->>'id'=q->0->>'id') then
  raise exception 'Past schedule pages overlap latest';end if;
 if exists(select from jsonb_array_elements(public.schools_exam_feed(t,b,'upcoming')) e where e->>'name'='Historical published dates') then
  raise exception 'Older exam appeared as upcoming';end if;
 if public.schools_exam_feed(t,'40000000-0000-4000-8000-000000000002','history')<>'[]'::jsonb then
  raise exception 'History exposed another branch';end if;
end $$;
reset role;
