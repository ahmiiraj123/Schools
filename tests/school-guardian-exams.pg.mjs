import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
const {PGlite}=await import(process.env.PGLITE_MODULE||'@electric-sql/pglite');
const db=new PGlite();
const source=name=>readFile(new URL('../supabase/migrations/'+name,import.meta.url),'utf8');
const id=n=>'00000000-0000-0000-0000-'+String(n).padStart(12,'0');
const [s1,s2,guardian,other,teacher,child,sibling,unlinked,foreign,former,now,next,math,art]=Array.from({length:14},(_,i)=>id(i+1));
const pct=70;
const date=(day)=>'current_date + '+day;
const name=(rows)=>rows.map(r=>r.name);
const scope=async actor=>{await db.exec('reset role');await db.query("select set_config('test.actor',$1,false)",[actor]);await db.exec('set role authenticated');};
const feed=(student,view,school=s1,limit=26,at=0)=>db.query('select public.schools_guardian_exam_feed($1,$2,$3,$4,$5) as result',[school,student,view,limit,at]).then(r=>r.rows[0].result);
const error42501=e=>e.code==='42501';
const setup=`create role authenticated; create role anon; create role service_role;
create schema auth; create schema schools_private;
grant usage on schema public,auth,schools_private to authenticated;
create function auth.uid() returns uuid stable language sql as $$ select nullif(current_setting('test.actor',true),'')::uuid $$;
create type public.school_role as enum('parent','teacher');
create table public.school_memberships(school_id uuid,user_id uuid,role public.school_role,active boolean default true);
create function schools_private.has_role(tenant uuid,roles public.school_role[]) returns boolean stable language sql security definer set search_path='' as $$
 select exists(select from public.school_memberships m where m.school_id=tenant and m.user_id=auth.uid() and m.active and m.role=any(roles))
$$;
create function schools_private.planning_zone(tenant uuid) returns text language sql as $$select 'UTC'::text$$;
create table public.school_students(school_id uuid,id uuid,class_id uuid,display_name text);
create table public.school_classes(school_id uuid,id uuid,name text);
create table public.school_subjects(school_id uuid,id uuid,name text);
create table public.school_exam_groups(school_id uuid,class_id uuid,id uuid,name text,passing_percentage numeric);
create table public.school_exams(school_id uuid,class_id uuid,subject_id uuid,id uuid,group_id uuid,name text,
 scheduled_at timestamptz,schedule_published_at timestamptz,published boolean,results_published_at timestamptz);
create table public.school_exam_results(school_id uuid,class_id uuid,exam_id uuid,student_id uuid,score_percent numeric);
create table schools_private.student_class_history(school_id uuid,class_id uuid,student_id uuid);
create table schools_private.guardians(school_id uuid,student_id uuid,guardian_user_id uuid,verified_at timestamptz);
`;
try{
 await db.exec(setup);
 const guardianFn=(await source('20261219010700_schools_guardian_attendance_calendar.sql')).match(/create function schools_private\.guardian_attendance_children\([\s\S]+?end \$\$;/)?.[0];
 assert.ok(guardianFn);await db.exec(guardianFn);
 await db.exec(await source('20261219012520_schools_guardian_exam_feed.sql'));
 await db.query(`insert into public.school_memberships values ($1,$3,'parent',true),($1,$4,'parent',true),($1,$5,'teacher',true),($2,$3,'parent',true)`,[s1,s2,guardian,other,teacher]);
 await db.query(`insert into public.school_students values($1,$3,$7,'Child'),($1,$4,$8,'Sibling'),($1,$5,$7,'Unverified'),($2,$6,$7,'Foreign')`,[s1,s2,child,sibling,unlinked,foreign,now,next]);
 await db.query(`insert into public.school_classes values($1,$3,'Current class'),($1,$4,'Sibling class'),($1,$5,'Former class'),($2,$3,'Another tenant');
 `.trim(),[s1,s2,now,next,former]);
 await db.query("insert into schools_private.guardians values($1,$2,$5,now()),($1,$3,$5,now()),($1,$4,$5,null),($6,$7,$8,now())",[s1,child,sibling,unlinked,guardian,s2,foreign,other]);
 await db.query("insert into schools_private.student_class_history values($1,$2,$4),($1,$3,$4),($1,$5,$6)",[s1,now,former,child,next,sibling]);
 await db.query("insert into public.school_subjects values($1,$3,'Maths'),($1,$4,'Art'),($2,$3,'Foreign subject')",[s1,s2,math,art]);
 const exam=async({n,title,day,cls=now,sub=math,school=s1,group=null,isPublic=true,released=false,own=null,student=child})=>{
  await db.query(`insert into public.school_exams values($1,$2,$3,$4,$5,$6,(${date(day)})::timestamptz+interval '10 hours',
   case when $7::boolean then now() else null end,$8,case when $8::boolean then now()+$9::int*interval '1 minute' else null end)`,
   [school,cls,sub,id(n),group,title,isPublic,released,n]);
  if(own!==null)await db.query('insert into public.school_exam_results values($1,$2,$3,$4,$5)',[school,cls,id(n),student,own]);
 };
 const group=async(n,title,cls=now)=>{await db.query('insert into public.school_exam_groups values($1,$2,$3,$4,$5)',[s1,cls,id(n),title,pct]);return id(n);};
 await exam({n:101,title:'Future schedule',day:4});
 await exam({n:102,title:'Today schedule',day:0});
 await exam({n:103,title:'Expired schedule',day:-5});
 await exam({n:104,title:'Draft paper',day:5,isPublic:false,own:88});
 const released=await group(201,'Published despite future day');
 await exam({n:105,title:'Paper',group:released,day:4,released:true,own:91});
 await exam({n:106,title:'Child-less former schedule',day:-10,cls:former});
 await exam({n:107,title:'Own historical result',day:-22,cls:former,released:true,own:50});
 await exam({n:108,title:'Peer-only historical mark',day:-11,cls:former,released:true,own:97,student:sibling});
 await exam({n:109,title:'Sibling schedule',day:5,cls:next});
 await exam({n:110,title:'Foreign schedule',day:3,school:s2});
 const partial=await group(202,'Partial publication');
 const withoutDate=await group(203,'Released result without a public date');
 await exam({n:113,title:'Hidden scheduled date',group:withoutDate,day:-15,isPublic:false,released:true,own:72});
 await exam({n:111,title:'Paper',group:partial,day:3,released:true,own:65});
 await exam({n:112,title:'Paper',group:partial,day:4,sub:art,released:false,own:69});
 await scope(guardian);
 const upcoming=await feed(child,'upcoming'),allPast=await feed(child,'past'),marks=await feed(child,'results');
 assert.deepEqual(name(upcoming),['Partial publication','Future schedule']);
 assert.deepEqual(name(await feed(child,'ongoing')),['Today schedule']);
 assert.deepEqual(name(allPast),['Released result without a public date','Own historical result','Published despite future day','Expired schedule']);
 assert.deepEqual(name(marks),['Released result without a public date','Partial publication','Own historical result','Published despite future day']);
 assert.deepEqual(marks.find(x=>x.name==='Partial publication').papers,[{subject:'Maths',score:65,remark:'Fail'}]);
 assert.deepEqual(marks.find(x=>x.name==='Published despite future day').papers,[{subject:'Maths',score:91,remark:'Pass'}]);
 assert.doesNotMatch(JSON.stringify(marks),/peer-only|passing_percentage|\"score\":(?:69|88|97)|student_id/i);
 assert.deepEqual(name(await feed(sibling,'upcoming')),['Sibling schedule']);
 assert.deepEqual(name(await feed(child,'results',s1,1,1)),['Partial publication']);
 assert.equal(allPast[0].papers[0].scheduled_at,null);
 await assert.rejects(()=>feed(unlinked,'upcoming'),error42501);
 await assert.rejects(()=>feed(foreign,'upcoming',s2),error42501);
 await assert.rejects(()=>feed(child,'garbage'),e=>e.code==='22023');
 await scope(teacher);await assert.rejects(()=>feed(child,'upcoming'),error42501);
 await db.exec('reset role; set role anon');await assert.rejects(()=>feed(child,'upcoming'),error42501);
 await db.exec('reset role');await db.query('update schools_private.guardians set verified_at=null where student_id=$1',[child]);
 await scope(guardian);await assert.rejects(()=>feed(child,'results'),error42501);
 console.log('Guardian exams: phases, released-only marks, partial publication, mapped remarks, verified links, sibling/tenant isolation, former-class evidence and paging passed.');
}finally{await db.close();}
