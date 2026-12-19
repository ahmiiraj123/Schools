import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
const {PGlite}=await import(process.env.PGLITE_MODULE||'@electric-sql/pglite');
const db=new PGlite();
const u=n=>'61000000-0000-0000-0000-'+String(n).padStart(12,'0');
const [school,other,paused,owner,admin,teacher,cross]=Array.from({length:7},(_,i)=>u(i+1));
const q=s=>"'"+s+"'";
await db.exec(`
create role anon;create role authenticated;create role service_role;
create schema auth;create schema schools_private;
create function auth.uid() returns uuid language sql stable as $$select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid$$;
create type public.school_role as enum ('owner','administrator','teacher','student','parent','librarian');
create table public.schools(id uuid primary key,name text,slug text,status text);
create table public.school_memberships(school_id uuid,user_id uuid,role public.school_role,active boolean);
create function schools_private.has_role(uuid,public.school_role[]) returns boolean language sql stable security definer as $$
 select exists(select from public.school_memberships m join public.schools s on s.id=m.school_id where m.school_id=$1
  and m.user_id=auth.uid() and m.active and m.role=any($2) and s.status='active')
$$;
insert into public.schools values
 (${q(school)},'Example School','example-school','active'),
 (${q(other)},'Other School','other-school','active'),
 (${q(paused)},'Paused School','paused-school','suspended');
insert into public.school_memberships values
 (${q(school)},${q(owner)},'owner',true),(${q(school)},${q(admin)},'administrator',true),
 (${q(school)},${q(teacher)},'teacher',true),(${q(other)},${q(cross)},'owner',true);
`);
await db.exec(readFileSync(new URL('../migrations/20261217046000_schools_recruitment.sql',import.meta.url),'utf8'));
const day=(await db.query("select ((now() at time zone 'UTC')::date+2)::text d")).rows[0].d;
const job={title:'Fixture librarian',role:'librarian',description:'Synthetic role description',location:'Main campus',closing_date:day};
const claim=async(user,role='authenticated')=>db.exec(`reset role; set role ${role}; set request.jwt.claim.sub=${q(user)};`);
const manage=async(action,input={},s=school)=>(await db.query('select public.schools_manage_recruitment($1,$2,$3) value',[s,action,JSON.stringify(input)])).rows[0].value;
const careers=async(action,input={},slug='example-school')=>(await db.query('select public.schools_public_careers($1,$2,$3) value',[slug,action,JSON.stringify(input)])).rows[0].value;
const code=want=>err=>err.code===want;

await db.exec(`
create function public.schools_portal_session_context(p_session text,p_kind text,p_school_id uuid) returns jsonb language sql as $$
 select case when p_session='fixture-session' and p_kind='job' and p_school_id='${school}'::uuid then
 jsonb_build_object('email','verified@example.invalid','intake_id','${u(35)}') end
$$;
revoke all on function public.schools_portal_session_context(text,text,uuid) from public,anon,authenticated;
grant execute on function public.schools_portal_session_context(text,text,uuid) to service_role;`);
await db.exec(readFileSync(new URL('../migrations/20261219003600_schools_verified_job_cv.sql',import.meta.url),'utf8'));
await claim(owner);
const draft=await manage('create',job);
const published=await manage('publish',{id:draft.id,updated_at:draft.updated_at});
const pdf=Buffer.from('%PDF-1.7\n%%EOF').toString('base64');
const apply=async(session='fixture-session',cv=pdf,s=school,v=published.id)=>(await db.query('select public.schools_submit_verified_job_application($1,$2,$3,$4,$5,$6) val',[session,s,v,'Verified applicant','Fixture only',cv])).rows[0].val;
for(const [who,role] of [[owner,'authenticated'],[teacher,'authenticated'],[owner,'anon']]){
 await claim(who,role);await assert.rejects(apply(),code('42501'));
}
await claim(owner,'service_role');
await assert.rejects(apply('wrong-session'),code('42501'));
await assert.rejects(apply('fixture-session',pdf,other),code('42501'));
await assert.rejects(apply('fixture-session',Buffer.from('Definitely not PDF').toString('base64')),code('22023'));
await assert.rejects(apply('fixture-session','A'.repeat(2796208)),code('22023'));
const made=await apply();assert.match(made.application_id,/^[a-f0-9-]{36}$/);
assert.deepEqual(await apply(),made);
assert.deepEqual(await careers('apply',{vacancy_id:published.id,name:'Legacy applicant',email:'legacy@example.invalid'}),{ok:true});
const pub=await careers('list');assert.deepEqual(Object.keys(pub.vacancies[0]).sort(),['closing_date','description','id','location','role','title']);
await assert.rejects(manage('download_cv',{id:made.application_id}),code('42501'));
await claim(cross);assert.equal(await manage('download_cv',{id:made.application_id},other),null);
await assert.rejects(manage('download_cv',{id:made.application_id}),code('42501'));
await claim(teacher);await assert.rejects(manage('download_cv',{id:made.application_id}),code('42501'));
await claim(admin);
const rows=await manage('applications',{vacancy_id:published.id});
const row=rows.find(x=>x.id===made.application_id), legacy=rows.find(x=>x.id!==made.application_id);
assert.equal(row.cv_available,true);assert.equal(row.contact_verified,true);
assert.equal(row.email,'verified@example.invalid');assert.equal(row.pdf_base64,undefined);
assert.equal(legacy.cv_available,false);assert.equal(legacy.contact_verified,false);
assert.equal((await manage('download_cv',{id:made.application_id})).pdf_base64,pdf);
await db.close();
console.log('Jobs fixtures: verified write only, exact school and reviewer scopes, PDF guard, idempotent replay, private attachments and unchanged legacy intake passed.');
