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
await claim(owner);
const draft=await manage('create',job);assert.equal(draft.status,'draft');
await assert.rejects(manage('create',{...job,role:'owner'}),code('22023'));
await assert.rejects(careers('list'),code('42501'));
await claim(teacher);await assert.rejects(manage('vacancies'),code('42501'));
await claim(owner,'anon');await assert.rejects(careers('list'),code('42501'));
await claim(owner,'service_role');assert.deepEqual((await careers('list')).vacancies,[]);
assert.equal(await careers('list',{},'paused-school'),null);
await assert.rejects(manage('vacancies'),code('42501'));
await claim(admin);
const published=await manage('publish',{id:draft.id,updated_at:draft.updated_at});
assert.equal(published.status,'published');
await assert.rejects(manage('edit',{...job,id:draft.id,updated_at:draft.updated_at}),code('40001'));
await claim(owner,'service_role');
const publicJob=(await careers('list')).vacancies[0];assert.deepEqual(Object.keys(publicJob).sort(),['closing_date','description','id','location','role','title']);
const applicant={vacancy_id:draft.id,name:'Example Applicant',email:'SYNTHETIC@example.org',message:'Fixture'};
assert.equal(await careers('apply',applicant,'other-school'),null);
assert.deepEqual(await careers('apply',applicant),{ok:true});
assert.deepEqual(await careers('apply',{...applicant,email:'synthetic@example.org',message:'Do not overwrite'}),{ok:true});
await claim(cross);
assert.deepEqual(await manage('applications',{vacancy_id:draft.id},other),[]);
await assert.rejects(manage('applications',{vacancy_id:draft.id}),code('42501'));
await claim(admin);
const applications=await manage('applications',{vacancy_id:draft.id});
assert.equal(applications.length,1);assert.equal(applications[0].message,'Fixture');assert.equal(applications[0].email,'synthetic@example.org');
const review=await manage('review',{id:applications[0].id,updated_at:applications[0].updated_at,status:'reviewing',review_notes:'Local fixture'});
assert.equal(review.status,'reviewing');assert.equal(review.review_notes,'Local fixture');
await assert.rejects(manage('review',{id:review.id,updated_at:applications[0].updated_at,status:'closed'}),code('40001'));
await db.exec(`reset role;
 insert into schools_private.recruitment_applications(school_id,vacancy_id,name,email)
 select ${q(school)},${q(draft.id)},'Synthetic rate fixture','fixture-'||i||'@example.org' from generate_series(1,119) i;`);
await claim(owner,'service_role');
await assert.rejects(careers('apply',{...applicant,email:'other@example.org'}),code('54000'));
assert.deepEqual(await careers('apply',applicant),{ok:true});
await claim(admin);
await manage('close',{id:draft.id,updated_at:published.updated_at});
await claim(owner,'service_role');assert.deepEqual((await careers('list')).vacancies,[]);
assert.equal(await careers('apply',applicant),null);
await db.close();
console.log('Recruitment fixtures: tenant scope, private contact, draft/publish/close, duplicate/rate handling and optimistic review passed.');
