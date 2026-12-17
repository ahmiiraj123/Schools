import {readFileSync} from 'node:fs';
const {PGlite}=await import(process.env.PGLITE_MODULE||'@electric-sql/pglite');
const db=new PGlite();
const src=name=>readFileSync(new URL('../migrations/'+name,import.meta.url),'utf8');
await db.exec(`
create role anon;create role authenticated;create role service_role;
create schema auth;create schema schools_private;grant usage on schema auth,schools_private to authenticated;
create table auth.users(id uuid primary key,email text,email_confirmed_at timestamptz,banned_until timestamptz,deleted_at timestamptz);
create function auth.uid() returns uuid language sql stable as $$select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid$$;
create type public.school_role as enum ('owner','principal','vice_principal','administrator','receptionist','accountant','hr_manager','teacher','librarian','transport_manager','driver','exam_officer','support_staff','nurse','student','parent');
create table public.schools(id uuid primary key,status text);
create table public.school_settings(school_id uuid primary key,currency text);
create table public.school_memberships(school_id uuid,user_id uuid,role public.school_role,active boolean,primary key(school_id,user_id,role));
create table public.school_staff_directory(school_id uuid,user_id uuid,staff_role public.school_role,display_name text,primary key(school_id,user_id));
create function schools_private.has_role(uuid,public.school_role[]) returns boolean language sql stable security definer as $$
 select exists(select from public.school_memberships m join public.schools s on s.id=m.school_id
  where m.school_id=$1 and m.user_id=auth.uid() and m.role=any($2) and m.active and s.status='active')
$$;
create table schools_private.audit_log(school_id uuid, action text,target_id uuid);
create function schools_private.log_write(uuid,text,uuid) returns void language sql security definer as $$
 insert into schools_private.audit_log values($1,$2,$3)
$$;
`);
await db.exec(src('20261215235600_schools_payroll.sql'));
const billing=src('20261217009500_schools_international_billing.sql');
await db.exec(billing.slice(billing.indexOf('create table schools_private.fee_currencies'),billing.indexOf('alter table public.school_class_monthly_fees')));
await db.exec(src('20261217018000_schools_teacher_pay_rules.sql'));
import assert from 'node:assert/strict';
for (const f of ['20261217025500_schools_pay_rule_templates.sql', '20261217030000_schools_direct_teacher_salary_bases.sql']) await db.exec(src(f));
const id=n=>'46000000-0000-0000-0000-'+String(n).padStart(12,'0');
const [school,foreign,owner,other,admin,hr,finance,teacher,helper,outsider,student,nowDirectoryInactive,run]=Array.from({length:13},(_,i)=>id(i+1));
const q=v=>"'"+v+"'";
await db.exec(`
 insert into public.schools values (${q(school)},'active'),(${q(foreign)},'active');
 insert into public.school_settings values (${q(school)},'GBP'),(${q(foreign)},'USD');
 insert into public.school_memberships values
 (${q(school)},${q(owner)},'owner',true),(${q(foreign)},${q(other)},'owner',true),
 (${q(school)},${q(admin)},'administrator',true),(${q(school)},${q(hr)},'hr_manager',true),
 (${q(school)},${q(finance)},'accountant',true),(${q(school)},${q(teacher)},'teacher',true),
 (${q(school)},${q(helper)},'receptionist',true),(${q(foreign)},${q(outsider)},'support_staff',true),
 (${q(school)},${q(student)},'student',true),(${q(school)},${q(nowDirectoryInactive)},'receptionist',false);
 insert into auth.users(id) values (${q(owner)}),(${q(other)}),(${q(admin)}),(${q(hr)});
 insert into public.school_staff_directory values (${q(school)},${q(teacher)},'teacher','Teacher fixture'),
 (${q(school)},${q(helper)},'receptionist','Helper fixture'),(${q(school)},${q(nowDirectoryInactive)},'receptionist','Inactive fixture'),
 (${q(foreign)},${q(outsider)},'support_staff','Foreign fixture');
 insert into public.school_payroll_runs(school_id,id,starts_on,ends_on,currency,status,approved_at) values
 (${q(school)},${q(run)},'2020-01-01','2020-01-31','GBP','approved','2020-02-01');
 insert into public.school_payroll_lines(school_id,run_id,employee_id,employee_name,gross_minor,deductions_minor) values
 (${q(school)},${q(run)},${q(teacher)},'Test teacher',90000,1000);
`);
const claim=(u,role='authenticated')=>db.exec(`reset role;set role ${role};set request.jwt.claim.sub=${q(u)}`);
const query=async(sql,args=[])=>(await db.query(sql,args)).rows;
const call=async(sql,args)=>(await query(sql,args))[0].r;
const attendance=(action,input={},s=school)=>call('select public.schools_employee_attendance($1,$2,$3) r',[s,action,input]);
const salary=(person,action,input={},s=school)=>call('select public.schools_employee_salary($1,$2,$3,$4) r',[s,person,action,input]);
const legacy=async(person,s=school)=>call('select public.schools_teacher_pay_rule($1,$2) r',[s,person]);
const table=(name)=>query('select * from '+name);
const rejects=(p,code='42501')=>assert.rejects(p,e=>e?.code===code);
await claim(owner);
await call("select public.schools_save_teacher_pay_rule($1,$2,'per_period',1600,'GBP') r",[school,teacher]);
await db.exec('reset role');
const untouched={};
for (const name of ['public.school_payroll_runs','public.school_payroll_lines','schools_private.teacher_pay_rules','schools_private.pay_rule_templates','schools_private.teacher_pay_template_assignments','schools_private.audit_log']) untouched[name]=await table(name);
await db.exec(src('20261217032000_schools_employee_attendance_salary.sql'));
for (const name in untouched) assert.deepEqual(await table(name),untouched[name],name);

await claim(owner);
assert.deepEqual(await attendance('roster'),[
 {employee_id:helper,display_name:'Helper fixture',staff_role:'receptionist'},
 {employee_id:teacher,display_name:'Teacher fixture',staff_role:'teacher'}
]);
assert.equal((await attendance('roster',{query:'teacher',limit:1}))[0].employee_id,teacher);
assert.deepEqual(await attendance('roster',{offset:2}),[]);
const range={starts_on:'2026-02-01',ends_on:'2026-02-28',employee_id:teacher};
const attendanceRow={employee_id:teacher,work_date:'2026-02-02',status:'present',scheduled_work_minutes:450,worked_minutes:430,updated_at:null};
assert.deepEqual(await attendance('list',range),[]);
let row=await attendance('save',attendanceRow);
assert.deepEqual({...row,display_name:undefined,updated_at:null},{...attendanceRow,display_name:undefined});
await rejects(attendance('save',attendanceRow),'40001');
await rejects(attendance('save',{...attendanceRow,employee_id:outsider}),'22023');
await rejects(attendance('save',{...attendanceRow,employee_id:nowDirectoryInactive}),'22023');
await rejects(attendance('save',{...attendanceRow,work_date:'2026-02-29'}),'22023');
await rejects(attendance('save',{...attendanceRow,status:'unmarked'}),'22023');
await rejects(attendance('save',{...attendanceRow,status:'absent',scheduled_work_minutes:0,worked_minutes:null}),'22023');
await rejects(attendance('save',{...attendanceRow,status:'holiday'}),'22023');
await rejects(attendance('save',{...attendanceRow,status:'unpaid_leave'}),'22023');
await rejects(attendance('save',{...attendanceRow,status:'present',scheduled_work_minutes:1.5}),'22023');
await rejects(attendance('list',{...range,ends_on:'2027-06-01'}),'22023');
await rejects(attendance('list',{...range,employee_id:outsider}),'22023');
await rejects(attendance('list',range,foreign));
await claim(hr);
const newRow=await attendance('save',{...row,status:'paid_leave',worked_minutes:null});
assert.notEqual(newRow.updated_at,row.updated_at);
await rejects(attendance('save',{...row,status:'absent',worked_minutes:null}),'40001');
await claim(admin);
for(const [i,status] of ['absent','unpaid_leave','holiday'].entries()){
 await attendance('save',{...attendanceRow,work_date:'2026-02-0'+(i+3),status,
  scheduled_work_minutes:status==='holiday'?0:450,worked_minutes:null});
}
await claim(finance);
assert.deepEqual((await attendance('list',{...range,limit:2})).map(x=>x.status),['holiday','unpaid_leave']);
assert.deepEqual((await attendance('list',{...range,limit:2,offset:2})).map(x=>x.status),['absent','paid_leave']);
await rejects(attendance('save',{...attendanceRow,work_date:'2026-02-10'}));
await rejects(salary(helper,'save',{basis:'monthly',currency:'GBP',rate_minor:10000,updated_at:null}));
await claim(owner);
let employee=await salary(helper,'read');
assert.equal(employee.configured,false);assert.equal(employee.school_currency,'GBP');
const salaryRow={basis:'per_hour',currency:'GBP',rate_minor:2400,updated_at:null};
employee=await salary(helper,'save',salaryRow);
assert.deepEqual([employee.configured,employee.source,employee.basis,employee.rate_minor],[true,'employee','per_hour',2400]);
await rejects(salary(helper,'save',salaryRow),'40001');
await rejects(salary(helper,'save',{...salaryRow,updated_at:employee.updated_at,basis:'per_period'}),'22023');
await rejects(salary(outsider,'save',salaryRow),'22023');
await rejects(salary(owner,'save',salaryRow));
assert.equal((await salary(teacher,'read')).rate_minor,1600);
const teacherOriginal=await legacy(teacher);
await rejects(salary(teacher,'save',salaryRow),'40001');
const updatedTeacher=await salary(teacher,'save',{...salaryRow,updated_at:teacherOriginal.updated_at,basis:'monthly',rate_minor:2500000});
assert.equal(updatedTeacher.source,'teacher');assert.equal((await legacy(teacher)).rate_minor,2500000);
await rejects(salary(student,'read'),'22023');
await rejects(db.query('select * from schools_private.employee_salary_rules'));
await rejects(db.query('select * from schools_private.employee_attendance'));
await claim(other);
assert.equal((await salary(outsider,'read',{},foreign)).school_currency,'USD');
await rejects(salary(teacher,'read'));
assert.deepEqual(await attendance('list',{...range,employee_id:outsider},foreign),[]);
await claim(teacher);
await rejects(attendance('roster'));
await rejects(salary(teacher,'read'));
await claim(teacher,'anon');
await rejects(attendance('roster'));
await db.exec('reset role');
for(const name of ['public.school_payroll_runs','public.school_payroll_lines','schools_private.pay_rule_templates','schools_private.teacher_pay_template_assignments']) assert.deepEqual(await table(name),untouched[name],name);
assert.deepEqual((await table('schools_private.employee_salary_rules')).map(x=>x.employee_id),[helper]);
assert.equal((await table('schools_private.employee_attendance')).length,4);
assert.equal((await query("select count(*)::int n from schools_private.audit_log where action='employee_attendance.saved'"))[0].n,5);
await db.close();
console.log('Employee attendance and salary: no write-by-default, school and role isolation, audited/stale-safe status edits, salary validation, single teacher source, approved payroll untouched passed.');
