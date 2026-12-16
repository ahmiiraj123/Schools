import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
const {PGlite}=await import(process.env.PGLITE_MODULE||'@electric-sql/pglite');
const db=new PGlite();
const id=n=>`00000000-0000-4000-8000-${String(n).padStart(12,'0')}`;
const t=id(1), foreign=id(2), c=id(3), branch=id(4), subject=id(5), other=id(6), child=id(7), peer=id(8), user=id(9), teacher=id(10), guardian=id(11);
await db.exec(`
create schema auth;create schema schools_private;create type public.school_role as enum ('owner','teacher','student','parent');
create function auth.uid() returns uuid language sql stable as $$select nullif(current_setting('test.user',true),'')::uuid$$;
create function schools_private.has_role(uuid,public.school_role[]) returns boolean language sql stable as $$select $1='${t}' and nullif(current_setting('test.role',true),'')::public.school_role=any($2)$$;
create function schools_private.academic_lead(uuid) returns boolean language sql stable as $$select schools_private.has_role($1,array['owner']::public.school_role[])$$;
create function schools_private.assignment_teacher(uuid,uuid,uuid) returns boolean language sql stable as $$select schools_private.has_role($1,array['teacher']::public.school_role[]) and auth.uid()='${teacher}' and $2='${c}' and $3='${subject}'$$;
create function schools_private.can_grade_assignment(uuid,uuid,uuid) returns boolean language sql stable as $$select schools_private.assignment_teacher($1,$2,$3)$$;
create function schools_private.exam_teacher_can_manage(uuid,uuid,uuid) returns boolean language sql stable as $$select schools_private.assignment_teacher($1,$2,$3)$$;
create function schools_private.planning_zone(uuid) returns text language sql stable as $$select 'UTC'$$;
create function schools_private.physical_result_status(numeric,boolean,numeric) returns text language sql immutable as $$select case when $2 then 'missed' when $1 >= $3 then 'pass' else 'fail' end$$;
create function schools_private.visible_register_status(uuid,uuid,uuid,timestamptz,text,boolean,timestamptz) returns text language sql stable as $$select $5$$;
create table public.school_students(school_id uuid, id uuid, class_id uuid,user_id uuid,display_name text);
create table public.school_classes(school_id uuid,id uuid,branch_id uuid,name text);
create table public.school_subjects(school_id uuid,id uuid,name text);
create table schools_private.guardians(school_id uuid,student_id uuid,guardian_user_id uuid);
create table schools_private.physical_assessments(school_id uuid,id uuid,class_id uuid,subject_id uuid,title text,assessed_on date,max_marks numeric,passing_marks numeric,published boolean);
create table schools_private.physical_assessment_pupils(school_id uuid,assessment_id uuid,student_id uuid,marks numeric,missed boolean);
create table public.school_assignments(school_id uuid,id uuid,class_id uuid,subject_id uuid,title text,due_at timestamptz,submission_type text,published boolean,passing_marks numeric,assignment_total_marks numeric,assignment_pass_marks numeric,scheduled_for timestamptz);
create table schools_private.assignment_quiz_results(school_id uuid,assignment_id uuid,student_id uuid,score int,total int);
create table schools_private.assignment_quiz_eligibility(school_id uuid,assignment_id uuid,student_id uuid,not_attempted boolean);
create table schools_private.assignment_quiz_keys(school_id uuid,assignment_id uuid,questions jsonb);
create table schools_private.assignment_marks(school_id uuid,assignment_id uuid,student_id uuid,score numeric,graded_at timestamptz);
create table public.school_exams(school_id uuid,id uuid,class_id uuid,subject_id uuid,group_id uuid,name text,scheduled_at timestamptz,published boolean);
create table public.school_exam_groups(school_id uuid,id uuid,name text,passing_percentage numeric);
create table public.school_exam_results(school_id uuid,exam_id uuid,student_id uuid,score_percent numeric);
create table schools_private.student_class_history(school_id uuid,student_id uuid,class_id uuid);
create table public.school_lessons(school_id uuid,id uuid,begins_at timestamptz,class_id uuid);
create table schools_private.lesson_attendance_publications(school_id uuid,lesson_id uuid,published_at timestamptz,pupil_ids uuid[]);
create table schools_private.lesson_attendance(school_id uuid,lesson_id uuid,student_id uuid,status text,teacher_draft boolean);
create table schools_private.lesson_attendance_corrections(school_id uuid,lesson_id uuid,student_id uuid);
create table public.school_attendance(school_id uuid,student_id uuid,day date,status text);
insert into public.school_students values ('${t}','${child}','${c}','${user}','Pupil'),('${t}','${peer}','${c}',null,'Peer');
insert into public.school_classes values ('${t}','${c}','${branch}','8A');
insert into public.school_subjects values ('${t}','${subject}','Maths'),('${t}','${other}','Science');
insert into schools_private.guardians values ('${t}','${child}','${guardian}');
insert into public.school_exam_groups values ('${t}','${id(31)}','Midterm',60);
insert into public.school_exams values
 ('${t}','${id(32)}','${c}','${subject}','${id(31)}','Maths',now(),true),
 ('${t}','${id(33)}','${c}','${other}','${id(31)}','Other subject',now(),true),
 ('${t}','${id(34)}','${c}','${subject}','${id(31)}','Draft',now(),false);
insert into public.school_exam_results values
 ('${t}','${id(32)}','${child}',60),('${t}','${id(33)}','${child}',55),('${t}','${id(34)}','${child}',90),('${t}','${id(32)}','${peer}',23);
insert into public.school_assignments values
 ('${t}','${id(40)}','${c}','${subject}','Quiz',now(),'quiz',true,5,null,null,null),
 ('${t}','${id(41)}','${c}','${subject}','Essay',now(),'physical',true,null,20,10,null),
 ('${t}','${id(42)}','${c}','${subject}','Future',now(),'physical',true,null,20,10,now()+interval '1 day');
insert into schools_private.assignment_quiz_results values ('${t}','${id(40)}','${child}',9,10);
insert into schools_private.assignment_marks values
 ('${t}','${id(41)}','${child}',0,now()),('${t}','${id(42)}','${child}',20,now());
insert into schools_private.physical_assessments values ('${t}','${id(50)}','${c}','${subject}','Class test',current_date,50,25,true);
insert into schools_private.physical_assessment_pupils values ('${t}','${id(50)}','${child}',null,true);
insert into public.school_attendance values ('${t}','${child}',current_date,'late'),
 ('${t}','${child}',current_date-1,'absent'),('${t}','${child}',current_date-2,'excused'),('${t}','${peer}',current_date,'absent');
`);
await db.exec(readFileSync(new URL('../migrations/20261217019000_schools_unified_student_performance.sql',import.meta.url),'utf8'));
async function acting(role,uid){await db.query("select set_config('test.role',$1,false),set_config('test.user',$2,false)",[role,uid]);}
async function feed(school=t,student=null,inBranch=branch){
 return (await db.query('select schools_private.assessment_performance($1,$2,$3,100,0) as data',[school,inBranch,student])).rows[0].data;
}
await acting('student',user);
const own=await feed();
assert.equal(own.length,5);
assert.ok(own.every(x=>x.student_id===child));
assert.deepEqual(own.map(r=>[r.source,r.status,r.marks]).sort(),[['assignment','fail',0],['exam','fail',55],['exam','pass',60],['online','pass',9],['physical','missed',null]]);
assert.deepEqual(await feed(t,peer),[]);
assert.deepEqual(await feed(t,child,id(100)),[]);
await assert.rejects(()=>feed(foreign),{code:'42501'});
const att=(await db.query("select schools_private.my_attendance_summary($1,'year',current_date) as data",[t])).rows[0].data;
assert.equal(att.present,0);assert.equal(att.late,1);assert.equal(att.absent,1);assert.equal(att.excused,1);
assert.equal(att.attendance_percent,50);
assert.equal(att.trend.reduce((a,r)=>a+r.marked,0),2);
assert.equal(att.trend.reduce((a,r)=>a+r.attended,0),1);
await acting('teacher',teacher);
assert.ok((await feed(t,child)).every(x=>x.subject_id===subject));
await acting('parent',guardian);
assert.equal((await feed(t,child)).length,5);
assert.deepEqual(await feed(t,peer),[]);
await acting('owner',teacher);
assert.equal((await feed(t,peer)).length,1);
await db.close();
console.log('All four sources, grade boundaries, draft and future exclusions, role scopes, and attendance totals verified.');
