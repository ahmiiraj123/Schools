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
const id=n=>'43000000-0000-0000-0000-'+String(n).padStart(12,'0');
const [school,other,owner,outsider,teacher,otherTeacher,teacherOnly,run,legacyTeacher]=Array.from({length:9},(_,i)=>id(i+1));
const q=x=>"'"+x+"'";
await db.exec(src('20261217025500_schools_pay_rule_templates.sql'));
await db.exec(`
 insert into public.schools values (${q(school)},'active'),(${q(other)},'active');
 insert into public.school_settings values (${q(school)},'GBP'),(${q(other)},'USD');
 insert into public.school_memberships values
 (${q(school)},${q(owner)},'owner',true),(${q(other)},${q(outsider)},'owner',true),
 (${q(school)},${q(teacher)},'teacher',true),(${q(school)},${q(legacyTeacher)},'teacher',true),
 (${q(school)},${q(teacherOnly)},'teacher',true),(${q(other)},${q(otherTeacher)},'teacher',true);
 insert into public.school_payroll_runs(school_id,id,starts_on,ends_on,currency,status,approved_at) values
 (${q(school)},${q(run)},'2020-01-01','2020-01-31','GBP','approved','2020-02-01');
 insert into public.school_payroll_lines(school_id,run_id,employee_id,employee_name,gross_minor,deductions_minor) values
 (${q(school)},${q(run)},${q(teacher)},'Test teacher',90000,1000);
`);
const claim=(u,role='authenticated')=>db.exec(`reset role;set role ${role};set request.jwt.claim.sub=${q(u)}`);
const query=async (sql,args=[])=> (await db.query(sql,args)).rows;
const call=async (sql,args)=> (await query(sql,args))[0].r;
const save=(basis,rate,who=teacher,s=school,c='GBP')=>call('select public.schools_save_teacher_pay_rule($1,$2,$3,$4,$5) r',[s,who,basis,rate,c]);
const read=(who=teacher,s=school)=>call('select public.schools_teacher_pay_rule($1,$2) r',[s,who]);
const template=async (action,input={})=>call('select public.schools_pay_rule_templates($1,$2,null,$3) r',[school,action,input]);
const assign=async (action,input={})=>call('select public.schools_teacher_template_rule($1,$2,$3,$4) r',[school,teacher,action,input]);
const table=(name)=>query('select * from '+name);
const rejects=(promise,code)=>assert.rejects(promise,e=>e?.code===code);
await claim(owner);
await save('per_day',10000);
const payOld=await save('per_period',12000,legacyTeacher);
const t=await template('save',{name:'Previous template',basis:'monthly',currency:'GBP',rate_minor:3300000,active:true});
await assign('save',{template_id:t.id,template_updated_at:t.updated_at,updated_at:null,override_rate_minor:3100000});
await rejects(save('monthly',3300000),'22023');
await claim(outsider);
const foreignOld=await save('per_day',50000,otherTeacher,other,'USD');
await db.exec('reset role');
const snapshots={};
for(const name of ['schools_private.teacher_pay_rules','schools_private.pay_rule_templates','schools_private.teacher_pay_template_assignments','public.school_payroll_runs','public.school_payroll_lines','schools_private.audit_log']) snapshots[name]=await table(name);
await db.exec(src('20261217030000_schools_direct_teacher_salary_bases.sql'));
for(const [name,before] of Object.entries(snapshots)) assert.deepEqual(await table(name),before,name+' must be unchanged during migration');

await claim(owner);
for(const [basis,rate] of [['monthly',2500000],['per_hour',1500],['per_day',10000],['per_period',1200]]) {
 const saved=await save(basis,rate);
 assert.deepEqual([saved.basis,saved.rate_minor,saved.currency],[basis,rate,'GBP']);
 assert.deepEqual(await read(),saved);
}
assert.deepEqual(await read(legacyTeacher),payOld);
await rejects(save('weekly',10000),'22023');
await rejects(save('monthly',0),'22023');
await rejects(save('monthly',1000000000001),'22023');
await rejects(save('monthly',10000,teacher,school,'QQQ'),'22023');
await rejects(save('monthly',10000,otherTeacher,school),'22023');
await rejects(save('monthly',10000,otherTeacher,other),'42501');
await rejects(read(otherTeacher,other),'42501');
await claim(outsider);
assert.deepEqual(await read(otherTeacher,other),foreignOld);
await claim(teacherOnly);
await rejects(save('monthly',10000,teacherOnly),'42501');
await rejects(read(teacherOnly),'42501');
await claim(teacherOnly,'anon');
await rejects(save('per_hour',10000,teacherOnly),'42501');
await db.exec('reset role');
for(const name of ['schools_private.pay_rule_templates','schools_private.teacher_pay_template_assignments','public.school_payroll_runs','public.school_payroll_lines']) assert.deepEqual(await table(name),snapshots[name],name+' must be unchanged after salary settings edits');
await db.close();
console.log('Direct teacher salary: all four bases, validated rates and currency, tenant/role denial, and unchanged legacy/template/approved payroll records passed.');
