import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
const {PGlite}=await import(process.env.PGLITE_MODULE||'@electric-sql/pglite');
const db=new PGlite();
const source=name=>readFile(new URL('../supabase/migrations/'+name,import.meta.url),'utf8');
const fixture=`create role authenticated; create role anon; create role service_role;
create schema auth; create schema schools_private;
grant usage on schema public,auth,schools_private to authenticated;
create function auth.uid() returns uuid stable language sql as $$ select nullif(current_setting('test.actor',true),'')::uuid $$;
create type public.school_role as enum('owner','principal','administrator','teacher','parent');
create table auth.users(id uuid primary key);
create table public.schools(id uuid primary key);
create table public.school_memberships(school_id uuid,user_id uuid,role public.school_role,active boolean default true,primary key(school_id,user_id,role));
create table public.school_students(school_id uuid,id uuid,class_id uuid,display_name text,primary key(school_id,id));
create table schools_private.teacher_classes(school_id uuid,class_id uuid,teacher_user_id uuid);
create table schools_private.guardians(school_id uuid,student_id uuid,guardian_user_id uuid);
create view schools_private.current_teacher_classes as select * from schools_private.teacher_classes;
create function schools_private.has_role(tenant uuid,roles public.school_role[] default null) returns boolean stable language sql security definer set search_path='' as $$
 select exists(select from public.school_memberships m where m.school_id=tenant and m.user_id=auth.uid() and m.active and (roles is null or m.role=any(roles)))
$$;
create function schools_private.planning_zone(tenant uuid) returns text language sql as $$select 'Europe/London'::text$$;`;
const id=(n)=>'00000000-0000-0000-0000-'+String(n).padStart(12,'0');
const [s1,s2,owner,teacher,other,guardian,student,unlinked,student2,class1,class2]=Array.from({length:11},(_,i)=>id(i+1));
const reject=error=>error.code==='42501';
const setActor=async actor=>{await db.exec('reset role');await db.query("select set_config('test.actor',$1,false)",[actor]);await db.exec('set role authenticated');};
const appt=(school,view='upcoming',offset=0)=>db.query('select public.schools_my_teacher_appointments($1,$2,$3) as data',[school,view,offset]).then(r=>r.rows[0].data);
try{
 await db.exec(fixture);
 await db.exec(await source('20261215235900_schools_family_services.sql'));
 const canonical=(await source('20261216214000_schools_canonical_teacher_links.sql')).match(/create or replace function schools_private\.family_teacher\([\s\S]+?\$\$;/)?.[0];
 assert.ok(canonical);
 await db.exec(canonical);
 await db.exec(`alter table public.school_students enable row level security;
  grant select on public.school_students to authenticated;
  create policy students_read on public.school_students for select to authenticated using (
   schools_private.family_teacher(school_id,id,auth.uid()) or schools_private.family_staff(school_id));
 `);
 await db.exec(await source('20261219012150_schools_teacher_my_appointments.sql'));
 await db.query('insert into public.schools values ($1),($2)',[s1,s2]);
 await db.query('insert into auth.users values($1),($2),($3),($4)',[owner,teacher,other,guardian]);
 await db.query(`insert into public.school_memberships(school_id,user_id,role) values
  ($1,$3,'owner'),($1,$4,'owner'),($1,$4,'teacher'),($1,$5,'teacher'),($1,$6,'parent'),($2,$4,'teacher')`,[s1,s2,owner,teacher,other,guardian]);
 await db.query("insert into public.school_students values($1,$3,$6,'Own pupil'),($1,$4,$7,'Unlinked pupil'),($2,$5,$7,'Other school pupil')",[s1,s2,student,unlinked,student2,class1,class2]);
 await db.query("insert into schools_private.teacher_classes values($1,$3,$5),($1,$3,$6),($2,$4,$5)",[s1,s2,class1,class2,teacher,other]);
 await db.query(`insert into public.school_family_appointments(school_id,student_id,teacher_user_id,guardian_user_id,starts_at,status)
 select x.school_id,x.student_id,x.teacher_id,$6,date_trunc('day',now())+x.days*interval '1 day'+x.minutes*interval '1 minute',x.status
  from (values ($1::uuid,$3::uuid,$5::uuid,1,0,'confirmed'),($1,$3,$5,2,0,'requested'),
  ($1,$3,$5,-1,0,'confirmed'),($1,$3,$5,-2,0,'requested'),($1,$3,$5,3,0,'declined'),
  ($1,$4,$5,4,0,'confirmed'),($2,$7,$5,5,0,'confirmed'),($1,$3,$8,6,0,'confirmed'))
  as x(school_id,student_id,teacher_id,days,minutes,status)`,[s1,s2,student,unlinked,teacher,guardian,student2,other]);
 await setActor(owner);await assert.rejects(()=>appt(s1),reject);
 await setActor(guardian);await assert.rejects(()=>appt(s1),reject);
 await setActor(teacher);
 const upcoming=await appt(s1);
 assert.deepEqual(upcoming.appointments.map(r=>[r.student_name,r.status]),[['Own pupil','confirmed'],['Own pupil','requested']]);
 assert.deepEqual(Object.keys(upcoming.appointments[0]).sort(),['starts_at','status','student_name']);
 assert.equal(upcoming.time_zone,'Europe/London');
 assert.equal(upcoming.has_more,false);
 assert.deepEqual((await appt(s1,'past')).appointments.map(r=>r.status),['declined','confirmed','requested']);
 assert.deepEqual((await appt(s2)).appointments.map(r=>r.student_name),['Other school pupil']);
 await assert.rejects(()=>appt(s1,'all'),error=>error.code==='22023');
 await db.exec('reset role');
 await db.query(`insert into public.school_family_appointments(school_id,student_id,teacher_user_id,guardian_user_id,starts_at,status)
 select $1,$2,$3,$4,date_trunc('day',now())+n*interval '1 day','requested' from generate_series(10,34) n`,[s1,student,teacher,guardian]);
 await setActor(teacher);
 const pageOne=await appt(s1);
 const pageTwo=await appt(s1,'upcoming',25);
 assert.equal(pageOne.appointments.length,25);
 assert.equal(pageOne.has_more,true);
 assert.equal(pageTwo.appointments.length,2);
 assert.equal(pageTwo.has_more,false);
 assert.ok(pageOne.appointments.at(-1).starts_at<pageTwo.appointments[0].starts_at);
 await db.exec('reset role');
 await db.query('delete from schools_private.teacher_classes where school_id=$1 and teacher_user_id=$2',[s1,teacher]);
 await setActor(teacher);
 assert.deepEqual((await appt(s1)).appointments,[]);
 await db.exec('reset role');
 await db.query("update public.school_memberships set active=false where school_id=$1 and user_id=$2 and role='teacher'",[s1,teacher]);
 await setActor(teacher);await assert.rejects(()=>appt(s1),reject);
 await db.exec('reset role;set role anon');await assert.rejects(()=>appt(s1),reject);
 console.log('My Appointments: own teacher + current class + school only; Owner and guardian denied; active role revocation, history, status, and restricted fields verified.');
}finally{await db.close();}
