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
await db.exec(src('20261217025500_schools_pay_rule_templates.sql'));
const id=n=>'42500000-0000-0000-0000-'+String(n).padStart(12,'0');
const [school,other,owner,admin,accountant,hr,teacher,second,foreignTeacher]=Array.from({length:9},(_,i)=>id(i+1));
const approved=id(10), draft=id(11);
const q=x=>"'"+x+"'";
await db.exec(`
 insert into public.schools values (${q(school)},'active'),(${q(other)},'active');
 insert into public.school_settings values (${q(school)},'GBP'),(${q(other)},'USD');
 insert into public.school_memberships values
 (${q(school)},${q(owner)},'owner',true),(${q(school)},${q(admin)},'administrator',true),
 (${q(school)},${q(accountant)},'accountant',true),(${q(school)},${q(hr)},'hr_manager',true),
 (${q(school)},${q(teacher)},'teacher',true),(${q(school)},${q(admin)},'teacher',true),
 (${q(school)},${q(second)},'teacher',true),(${q(other)},${q(foreignTeacher)},'teacher',true),
 (${q(other)},${q(owner)},'owner',true);
 insert into public.school_payroll_runs(school_id,id,starts_on,ends_on,currency,status,approved_at) values
 (${q(school)},${q(approved)},'2020-01-01','2020-01-31','GBP','approved','2020-02-01'),
 (${q(school)},${q(draft)},'2020-02-01','2020-02-29','GBP','draft',null);
 insert into public.school_payroll_lines(school_id,run_id,employee_id,employee_name,gross_minor,deductions_minor) values
 (${q(school)},${q(approved)},${q(teacher)},'Test teacher',90000,1000),
 (${q(school)},${q(draft)},${q(teacher)},'Test teacher',45000,2500);
`);
const claim=(u,role='authenticated')=>db.exec(`reset role;set role ${role};set request.jwt.claim.sub=${q(u)}`);
const call=async (sql,args)=>(await db.query(sql,args)).rows[0].r;
const catalog=(action='list',input={},tid=null,s=school)=>call('select public.schools_pay_rule_templates($1,$2,$3,$4) r',[s,action,tid,input]);
const assignment=(who=teacher,action='read',input={},s=school)=>call('select public.schools_teacher_template_rule($1,$2,$3,$4) r',[s,who,action,input]);
const rejects=(x,code)=>assert.rejects(x,e=>e?.code===code);
const initial={name:'Monthly baseline',basis:'monthly',currency:'GBP',rate_minor:3000000,deduction_day_minor:120000,deduction_hour_minor:12000,active:true};
await claim(owner);
assert.deepEqual(await catalog(),[]);
const template=await catalog('save',initial);
assert.equal(template.rate_minor,3000000);
assert.equal(template.minor_digits,2);
const elsewhere=await catalog('save',{...initial,currency:'USD'},null,other);
for(const basis of ['per_day','per_hour','per_period']){
 const x=await catalog('save',{...initial,name:basis,basis,deduction_day_minor:null,deduction_hour_minor:null});
 assert.equal(x.deduction_day_minor,0);
}
await rejects(catalog('save',{...initial,name:'monthly baseline'}),'23505');
await rejects(catalog('save',{...initial,rate_minor:2.5}),'22023');
await rejects(catalog('save',{...initial,updated_at:template.updated_at,currency:'USD'},template.id),'22023');
await rejects(catalog('save',{...initial,updated_at:template.updated_at},elsewhere.id),'22023');
const legacy=await call("select public.schools_save_teacher_pay_rule($1,$2,'per_period',10000,'GBP') r",[school,teacher]);
assert.equal(legacy.basis,'per_period');
let empty=await assignment();
assert.equal(empty.configured,false);assert.equal(empty.legacy.rate_minor,10000);
let input={template_id:template.id,template_updated_at:template.updated_at,updated_at:null,override_rate_minor:2500000};
await rejects(assignment(foreignTeacher,'save',input),'22023');
await rejects(assignment(teacher,'save',{...input,template_id:elsewhere.id,template_updated_at:elsewhere.updated_at}),'22023');
await rejects(assignment(teacher,'save',{...input,template_updated_at:null}),'40001');
let set=await assignment(teacher,'save',input);
assert.deepEqual([set.rate_minor,set.deduction_day_minor,set.deduction_hour_minor],[2500000,100000,10000]);
await rejects(call('select schools_private.scaled_pay_deduction(1,1,2) r',[]),'42501');
const tiny=await catalog('save',{...initial,name:'Rounding fixture',rate_minor:3,deduction_day_minor:1,deduction_hour_minor:2});
const rounded=await assignment(second,'save',{template_id:tiny.id,template_updated_at:tiny.updated_at,updated_at:null,override_rate_minor:2});
assert.deepEqual([rounded.deduction_day_minor,rounded.deduction_hour_minor],[1,1]);
await rejects(assignment(second,'save',{template_id:tiny.id,template_updated_at:tiny.updated_at,updated_at:rounded.updated_at,override_rate_minor:1000000000001}),'22023');
await assignment(second,'save',{template_id:null,updated_at:rounded.updated_at});
const boundData={...initial,name:'Bound fixture',rate_minor:100,deduction_day_minor:1000000000000};
const bound=await catalog('save',boundData);
const subject={template_id:bound.id,template_updated_at:bound.updated_at,updated_at:null,override_rate_minor:200};
await rejects(assignment(second,'save',subject),'22023');
const near=await assignment(second,'save',{...subject,override_rate_minor:100});
assert.equal(near.deduction_day_minor,1000000000000);
await rejects(catalog('save',{...boundData,rate_minor:50,updated_at:bound.updated_at},bound.id),'22023');
await assignment(second,'save',{template_id:null,updated_at:near.updated_at});
await rejects(assignment(teacher,'save',input),'40001');
await rejects(assignment(teacher,'save',{...input,override_rate_minor:0,updated_at:set.updated_at}),'22023');
await rejects(catalog('save',{...initial,updated_at:'2000-01-01T00:00:00Z'},template.id),'40001');
let archived=await catalog('save',{...initial,active:false,updated_at:template.updated_at},template.id);
assert.equal((await assignment()).template_active,false);
await rejects(assignment(second,'save',{...input,template_updated_at:archived.updated_at}),'22023');
set=await assignment(teacher,'save',{...input,override_rate_minor:null,template_updated_at:archived.updated_at,updated_at:set.updated_at});
assert.equal(set.rate_minor,3000000);
await claim(accountant);
assert.equal((await assignment()).rate_minor,3000000);
await rejects(assignment(teacher,'save',{template_id:null,updated_at:set.updated_at}),'42501');
assert.ok((await catalog()).length>=4);
await claim(hr);
assert.ok((await catalog()).length>=4);
await claim(admin);
await rejects(assignment(admin,'save',{...input}),'42501');
empty=await assignment(teacher,'save',{template_id:null,updated_at:set.updated_at});
assert.equal(empty.configured,false);
assert.equal(empty.legacy.rate_minor,10000);
await claim(teacher);
await rejects(catalog(),'42501');
await rejects(assignment(),'42501');
await rejects(db.query('select * from schools_private.teacher_pay_template_assignments'),'42501');
await claim(teacher,'anon');
await rejects(catalog(),'42501');
await db.exec('reset role');
assert.deepEqual((await db.query('select status from public.school_payroll_runs order by starts_on')).rows,[{status:'approved'},{status:'draft'}]);
assert.deepEqual((await db.query('select gross_minor,deductions_minor,net_minor from public.school_payroll_lines order by run_id')).rows,[
 {gross_minor:90000,deductions_minor:1000,net_minor:89000},
 {gross_minor:45000,deductions_minor:2500,net_minor:42500}
]);
assert.ok((await db.query("select count(*)::int n from schools_private.audit_log where action='payroll.rule_template_saved'")).rows[0].n>=6);
await db.close();
console.log('Reusable payroll: four bases, proportional overrides, tenant/role isolation, archive, revision guards, audit, legacy preservation and no payroll mutations passed.');
