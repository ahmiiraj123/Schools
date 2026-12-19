import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
const {PGlite}=await import(process.env.PGLITE_MODULE||'@electric-sql/pglite');
const db=new PGlite();
const uuid=n=>'66000000-0000-0000-0000-'+String(n).padStart(12,'0');
const [school,other,teacher,owner,outsider,klass,wrongClass,subject,pupil,leave,legacy,unmarked,newPupil,wrongPupil,foreignPupil,published,expired,editable,otherLesson,future]=Array.from({length:20},(_,i)=>uuid(i+1));
await db.exec(`
create role anon;create role authenticated;create role service_role;
create schema auth;create schema schools_private;
create function auth.uid() returns uuid language sql stable as $$select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid$$;
create table public.school_lessons(school_id uuid,id uuid,class_id uuid,teacher_user_id uuid,subject_id uuid,begins_at timestamptz,ends_at timestamptz);
create table public.school_students(school_id uuid,id uuid,class_id uuid);
create table public.school_teacher_subjects(school_id uuid,class_id uuid,subject_id uuid,teacher_user_id uuid);
create table schools_private.period_teacher_overrides(school_id uuid,lesson_id uuid,class_id uuid,subject_id uuid,teacher_user_id uuid);
create table schools_private.lesson_attendance_publications(school_id uuid,lesson_id uuid,published_at timestamptz,pupil_ids uuid[]);
create table schools_private.lesson_attendance_corrections(id uuid default gen_random_uuid(),school_id uuid,lesson_id uuid,student_id uuid,status text,previous_status text,reason text,actor_id uuid,corrected_at timestamptz default clock_timestamp());
create table schools_private.lesson_attendance(school_id uuid,lesson_id uuid,student_id uuid,status text,teacher_draft bool);
create table schools_private.teacher_permissions(school_id uuid,teacher_user_id uuid,action text,active bool);
create table schools_private.student_leave(school_id uuid,student_id uuid);
create table schools_private.activity(school_id uuid, action text, object_id uuid);
create function schools_private.teacher_action_allowed(uuid,text) returns bool language sql stable as $$select exists(select from schools_private.teacher_permissions where school_id=$1 and teacher_user_id=auth.uid() and action=$2 and active)$$;
create function schools_private.lock_teacher_action_allowed(uuid,text) returns bool language plpgsql volatile as $$begin perform from schools_private.teacher_permissions where school_id=$1 and teacher_user_id=auth.uid() and action=$2 for share;return schools_private.teacher_action_allowed($1,$2);end$$;
create function schools_private.owns_exact_lesson(uuid,uuid,uuid,uuid,uuid) returns bool language sql stable as $$select auth.uid()=$4 and exists (select from public.school_teacher_subjects x where (x.school_id,x.class_id,x.subject_id,x.teacher_user_id)=($1,$3,$5,$4))$$;
create function schools_private.lock_attendance_register(uuid,uuid) returns void language sql as $$select pg_advisory_xact_lock(hashtext($1::text||$2::text)::bigint)$$;
create function schools_private.student_leave_lock(uuid,uuid) returns void language sql as $$select pg_advisory_xact_lock(hashtext($1::text||'leave:'||$2::text)::bigint)$$;
create function schools_private.student_leave_covers(uuid,uuid,timestamptz) returns bool language sql stable as $$select exists(select from schools_private.student_leave where school_id=$1 and student_id=$2)$$;
create function schools_private.register_leave_covers(uuid,uuid,timestamptz,timestamptz) returns bool language sql stable as $$select false$$;
create function schools_private.lesson_attendance_deadline(uuid,timestamptz) returns timestamptz language sql stable as $$select $2+interval '2 days'$$;
create function schools_private.visible_register_status(uuid,uuid,uuid,timestamptz,text,bool,timestamptz) returns text language sql stable as $$
 select coalesce((select status from schools_private.lesson_attendance_corrections x where (x.school_id,x.lesson_id,x.student_id)=($1,$2,$3) order by corrected_at desc,id desc limit 1),case when $6 and $7 is null then null else $5 end)
$$;
create function schools_private.log_write(uuid,text,uuid) returns void language sql as $$insert into schools_private.activity values($1,$2,$3)$$;
insert into public.school_students values
('${school}','${pupil}','${klass}'),('${school}','${leave}','${klass}'),('${school}','${legacy}','${klass}'),('${school}','${unmarked}','${klass}'),('${school}','${newPupil}','${klass}'),('${school}','${wrongPupil}','${wrongClass}'),('${other}','${foreignPupil}','${klass}');
insert into public.school_teacher_subjects values ('${school}','${klass}','${subject}','${teacher}'),('${other}','${klass}','${subject}','${outsider}');
insert into public.school_lessons select '${school}',id::uuid,'${klass}',actor::uuid,'${subject}',now()+b,now()+e
 from (values ('${published}','${teacher}',interval '-2 hours',interval '-1 hour'),
 ('${expired}','${teacher}',interval '-60 hours',interval '-59 hours'),
 ('${editable}','${teacher}',interval '-25 hours',interval '-24 hours'),
 ('${otherLesson}','${outsider}',interval '-60 hours',interval '-59 hours'),
 ('${future}','${teacher}',interval '1 hour',interval '2 hours')) x(id,actor,b,e);
insert into schools_private.lesson_attendance_publications values ('${school}','${published}',now(),array['${pupil}'::uuid,'${leave}'::uuid,'${legacy}'::uuid,'${unmarked}'::uuid]);
insert into schools_private.student_leave values ('${school}','${leave}');
insert into schools_private.lesson_attendance values
('${school}','${published}','${pupil}','absent',true),
('${school}','${published}','${leave}','present',true),
('${school}','${published}','${legacy}','present',false),
('${school}','${published}','${newPupil}','absent',true),
('${school}','${expired}','${pupil}','absent',true),
('${school}','${editable}','${pupil}','absent',true);
insert into schools_private.teacher_permissions values
('${school}','${teacher}','attendance_correct_locked',false),
('${school}','${teacher}','attendance_publish',true),
('${other}','${outsider}','attendance_correct_locked',true);
`);
const migration=process.env.TEACHER_ATTENDANCE_SQL??readFileSync(new URL('../migrations/20261219010300_schools_teacher_locked_attendance_corrections.sql',import.meta.url),'utf8');
await db.exec(migration);
const value=async (sql,args=[]) => (await db.query(sql,args)).rows[0].value;
const claim=uid=>db.exec(`set request.jwt.claim.sub='${uid}'`);
const can=(lesson=published,tenant=school)=>value('select public.schools_teacher_locked_attendance_can_correct($1,$2) value',[tenant,lesson]);
const correct=({lesson=published,p=pupil,mark='late',reason='Checked with school',tenant=school}={})=>value('select public.schools_teacher_correct_locked_lesson_attendance($1,$2,$3,$4,$5) value',[tenant,lesson,p,mark,reason]);
const code=n=>err=>err.code===n;
await claim(teacher);
assert.equal(await can(),false);
await assert.rejects(correct(),code('42501'));
await db.exec("update schools_private.teacher_permissions set active=true where school_id='"+school+"' and action='attendance_correct_locked'");
assert.equal(await can(),true);
assert.equal(await can(expired),true);
assert.equal(await can(editable),false);
assert.equal(await can(future),false);
assert.equal(await can(otherLesson),false);
await claim(owner);assert.equal(await can(),false);await assert.rejects(correct(),code('42501'));
await claim(outsider);assert.equal(await can(),false);await assert.rejects(correct(),code('42501'));
await claim(teacher);
await assert.rejects(correct({tenant:other}),code('42501'));
await assert.rejects(correct({lesson:otherLesson}),code('42501'));
await assert.rejects(correct({p:wrongPupil}),code('42501'));
await assert.rejects(correct({p:foreignPupil}),code('42501'));
await assert.rejects(correct({p:newPupil}),code('42501'));
await assert.rejects(correct({p:leave}),code('P0018'));
await assert.rejects(correct({p:legacy}),code('P0020'));
await assert.rejects(correct({p:unmarked}),code('P0020'));
await assert.rejects(correct({lesson:expired,p:unmarked}),code('P0020'));
await assert.rejects(correct({lesson:editable}),code('P0020'));
await assert.rejects(correct({lesson:future}),code('P0020'));
await assert.rejects(correct({reason:'  \t\n '}),code('22023'));
await assert.rejects(correct({reason:'x'.repeat(501)}),code('22023'));
await assert.rejects(correct({mark:'absent'}),code('22023'));
await db.exec('set role authenticated');
assert.deepEqual(await correct({reason:'  Checked with school  '}),{corrected:true});
assert.deepEqual(await correct({lesson:expired,mark:'present'}),{corrected:true});
await db.exec('reset role');
const rows=(await db.query('select lesson_id,status,previous_status,reason,actor_id from schools_private.lesson_attendance_corrections order by lesson_id')).rows;
assert.deepEqual(rows,[{lesson_id:published,status:'late',previous_status:'absent',reason:'Checked with school',actor_id:teacher},{lesson_id:expired,status:'present',previous_status:'absent',reason:'Checked with school',actor_id:teacher}]);
assert.equal(await value("select count(*)::int value from schools_private.activity where action='lesson.attendance_corrected'"),2);
assert.equal(await value("select count(*)::int value from schools_private.lesson_attendance_publications"),1);
assert.equal(await value("select count(*)::int value from schools_private.lesson_attendance where status='absent'"),4);
await db.exec('set role anon');await assert.rejects(correct(),code('42501'));await db.exec('reset role');
await db.exec("update schools_private.teacher_permissions set active=false where school_id='"+school+"' and action='attendance_correct_locked'");
assert.equal(await can(),false);await assert.rejects(correct({mark:'present'}),code('42501'));
await db.close();
console.log('Teacher corrections: scoped grant and revocation, locked-only real evidence, no leave or legacy bypass, unchanged originals, and audit trail passed.');
