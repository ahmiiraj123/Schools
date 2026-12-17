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
await db.exec("alter table public.school_settings add column timezone text not null default 'UTC'");
for (const f of ['20261217025500_schools_pay_rule_templates.sql','20261217030000_schools_direct_teacher_salary_bases.sql','20261217032000_schools_employee_attendance_salary.sql']) await db.exec(src(f));
const id=n=>'47000000-0000-0000-0000-'+String(n).padStart(12,'0');
const [s,foreign,owner,foreignOwner,hr,ordinary,monthly,daily,hourly,legacy,outside,big]=Array.from({length:12},(_,i)=>id(i+1));
const q=v=>"'"+v+"'";
await db.exec(`
 insert into public.schools values (${q(s)},'active'),(${q(foreign)},'active');
 insert into public.school_settings values (${q(s)},'GBP','UTC'),(${q(foreign)},'USD','UTC');
 insert into auth.users(id) values ${[owner,foreignOwner,hr,ordinary,monthly,daily,hourly,legacy,outside,big].map(x=>'('+q(x)+')').join(',')};
 insert into public.school_memberships values
 (${q(s)},${q(owner)},'owner',true),(${q(foreign)},${q(foreignOwner)},'owner',true),
 (${q(s)},${q(hr)},'hr_manager',true),(${q(s)},${q(ordinary)},'receptionist',true),
 (${q(s)},${q(monthly)},'teacher',true),(${q(s)},${q(legacy)},'teacher',true),
 (${q(s)},${q(daily)},'receptionist',true),(${q(s)},${q(hourly)},'receptionist',true),
 (${q(s)},${q(big)},'support_staff',true),(${q(foreign)},${q(outside)},'support_staff',true);
 insert into public.school_staff_directory values
 (${q(s)},${q(monthly)},'teacher','Monthly fixture'),(${q(s)},${q(legacy)},'teacher','Legacy fixture'),
 (${q(s)},${q(daily)},'receptionist','Daily fixture'),(${q(s)},${q(hourly)},'receptionist','Hourly fixture'),
 (${q(s)},${q(big)},'support_staff','Limit fixture'),(${q(foreign)},${q(outside)},'support_staff','Foreign fixture');
 insert into schools_private.teacher_pay_rules(school_id,teacher_id,basis,rate_minor,currency) values
 (${q(s)},${q(monthly)},'monthly',2500000,'GBP'),(${q(s)},${q(legacy)},'per_period',1000,'GBP');
 insert into schools_private.employee_salary_rules(school_id,employee_id,membership_role,basis,rate_minor,currency) values
 (${q(s)},${q(daily)},'receptionist','per_day',10000,'GBP'),(${q(s)},${q(hourly)},'receptionist','per_hour',1251,'GBP'),
 (${q(s)},${q(big)},'support_staff','per_hour',1000000000000,'GBP');
 insert into schools_private.employee_attendance(school_id,employee_id,work_date,status,scheduled_work_minutes,worked_minutes)
 select ${q(s)},person::uuid, day::date,
  case extract(day from day)::int when 1 then 'present' when 2 then 'absent' when 3 then 'paid_leave' when 4 then 'unpaid_leave' else 'holiday' end,
  case extract(day from day)::int when 1 then 480 when 2 then 480 when 3 then 240 when 4 then 90 else 0 end,
  case extract(day from day)::int when 1 then 480 end
 from unnest(array[${[monthly,daily,hourly,legacy,big].map(q)}]) person cross join generate_series('2024-02-01'::date,'2024-02-29'::date,'1 day') day;
 insert into public.school_payroll_runs(school_id,id,starts_on,ends_on,currency,status,approved_at) values
 (${q(s)},${q(id(50))},'2024-01-10','2024-01-20','GBP','approved','2024-02-01');
`);
const claim=(u,role='authenticated')=>db.exec(`reset role;set role ${role};set request.jwt.claim.sub=${q(u)}`);
const query=async(sql,args=[])=>(await db.query(sql,args)).rows;
const call=async(sql,args)=>(await query(sql,args))[0].r;
const payroll=(action,input,school=s)=>call('select public.schools_generate_attendance_payroll($1,$2,$3) r',[school,action,input]);
const attendance=(input)=>call("select public.schools_employee_attendance($1,'save',$2) r",[s,input]);
const rejects=(p,code)=>assert.rejects(p,e=>e?.code===code);
const before=await query('select * from public.school_payroll_runs');
await db.exec(src('20261217033000_schools_attendance_payroll_draft.sql'));
assert.deepEqual(await query('select * from public.school_payroll_runs'),before);
assert.deepEqual(await query('select * from schools_private.attendance_payroll_generations'),[]);
await claim(hr);
const pick={month:'2024-02',currency:'GBP',employee_ids:[hourly,daily,monthly]};
let preview=await payroll('preview',pick);
assert.equal(preview.ready,true);
assert.equal(preview.starts_on,'2024-02-01');
assert.equal(preview.ends_on,'2024-02-29');
assert.match(preview.preview_revision,/^[0-9a-f]{64}$/);
const pay=(p,who)=>{const l=p.lines.find(x=>x.employee_id===who);return [l.gross_minor,l.deductions_minor,l.net_minor];};
assert.deepEqual(pay(preview,monthly),[2500000,172414,2327586]);
assert.deepEqual(pay(preview,daily),[40000,20000,20000]);
assert.deepEqual(pay(preview,hourly),[26897,11885,15012]);
const line=who=>preview.lines.find(x=>x.employee_id===who);
assert.equal(line(hourly).scheduled_minutes,1290);
assert.equal(line(hourly).unpaid_minutes,570);
assert.equal(line(hourly).marked_days,29);
assert.equal((await payroll('preview',{...pick,month:'2024-01'})).issues[0],'period_already_exists');
assert.equal((await payroll('preview',{...pick,month:'2099-01'})).issues[0],'month_not_closed');
assert.equal((await payroll('preview',{...pick,currency:'USD'})).lines[0].issues[0],'currency_mismatch');
assert.equal((await payroll('preview',{...pick,employee_ids:[outside]})).lines[0].issues[0],'ineligible_employee');
assert.equal((await payroll('preview',{...pick,employee_ids:[legacy]})).lines[0].issues[0],'legacy_per_period');
assert.equal((await payroll('preview',{...pick,employee_ids:[big]})).lines[0].issues[0],'amount_exceeds_limit');
await rejects(payroll('preview',{...pick,employee_ids:[daily,daily]}),'22023');
await rejects(payroll('preview',{...pick,month:'2024-2'}),'22023');
await rejects(payroll('preview',pick,foreign),'42501');
await rejects(payroll('generate',{...pick,preview_revision:preview.preview_revision}),'22023');
await db.exec('reset role');
assert.deepEqual(await query('select * from public.school_payroll_runs'),before);
assert.deepEqual(await query('select * from public.school_payroll_lines'),[]);
const rows=await query(`select * from schools_private.employee_attendance where employee_id=${q(hourly)} and work_date='2024-02-01'`);
await db.exec(`delete from schools_private.employee_attendance where employee_id=${q(hourly)} and work_date='2024-02-01'`);
await claim(hr);
const pending=await payroll('preview',pick);
assert.equal(pending.ready,false);assert.equal(pending.preview_revision,null);
assert.deepEqual(pending.lines.find(x=>x.employee_id===hourly).missing_dates,['2024-02-01']);
await rejects(payroll('generate',{...pick,review_full_month:true,preview_revision:preview.preview_revision}),'40001');
const row=rows[0];
const restored=await attendance({employee_id:hourly,work_date:row.work_date.toISOString().slice(0,10),status:'present',scheduled_work_minutes:480,worked_minutes:300,updated_at:null});
const partial=await payroll('preview',pick);
assert.deepEqual(partial.lines.find(x=>x.employee_id===hourly).issues,['reconcile_work_minutes']);
await attendance({employee_id:hourly,work_date:'2024-02-01',status:'present',scheduled_work_minutes:480,worked_minutes:480,updated_at:restored.updated_at});
await rejects(payroll('generate',{...pick,review_full_month:true,preview_revision:preview.preview_revision}),'40001');
preview=await payroll('preview',pick);
await claim(owner);
const old=await call("select public.schools_employee_salary($1,$2,'read','{}') r",[s,daily]);
await call("select public.schools_employee_salary($1,$2,'save',$3) r",[s,daily,{basis:'per_day',rate_minor:10500,currency:'GBP',updated_at:old.updated_at}]);
await rejects(payroll('generate',{...pick,review_full_month:true,preview_revision:preview.preview_revision}),'40001');
preview=await payroll('preview',pick);
const request={...pick,review_full_month:true,preview_revision:preview.preview_revision};
const generated=await payroll('generate',request);
assert.equal(generated.status,'draft');assert.equal(generated.reused,false);
assert.deepEqual(pay(generated,daily),[42000,21000,21000]);
const retry=await payroll('generate',request);
assert.equal(retry.run_id,generated.run_id);assert.equal(retry.reused,true);
await rejects(payroll('generate',{...request,employee_ids:[daily]}),'22023');
assert.equal((await payroll('preview',pick)).existing_run_id,generated.run_id);
await rejects(db.query('select * from schools_private.attendance_payroll_generations'),'42501');
await claim(ordinary);
await rejects(payroll('preview',pick),'42501');
await claim(ordinary,'anon');
await rejects(payroll('preview',pick),'42501');
await db.exec('reset role');
assert.deepEqual((await query('select status from public.school_payroll_runs order by starts_on')).map(x=>x.status),['approved','draft']);
assert.equal((await query('select * from public.school_payroll_lines')).length,3);
assert.equal((await query("select count(*)::int n from schools_private.audit_log where action='payroll.attendance_draft_generated'"))[0].n,1);
await db.close();
console.log('Attendance payroll preview and draft: leap-month divisor, day/hour rounding, no partial or duplicate deductions, evidence/salary revision, scope, closed month, no overwrites and no automatic approval passed.');
