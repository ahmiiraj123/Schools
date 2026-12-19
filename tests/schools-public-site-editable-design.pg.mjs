import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
const {PGlite}=await import(process.env.PGLITE_MODULE||'@electric-sql/pglite');
const db=new PGlite(),id='00000000-0000-4000-8000-000000000001',other='00000000-0000-4000-8000-000000000002';
const fixture=async name=>readFile(new URL('../supabase/migrations/'+name,import.meta.url),'utf8');
try{
 await db.exec(`
 create role anon;create role authenticated;create role service_role;
 create schema schools_private;create type public.school_role as enum('owner','teacher');
 create table public.schools(id uuid primary key,status text,slug text,name text);
 insert into public.schools values ('${id}','active','first-school','First School'),('${other}','active','second-school','Second School');
 create function schools_private.has_role(p uuid, public.school_role[]) returns boolean language sql stable as $$
 select current_setting('fixture.owner_school',true)=p::text $$;`);
 await db.exec(await fixture('20261219004000_schools_public_site_settings.sql'));
 const patch=await fixture('20261219013400_schools_public_site_editable_design.sql').catch(e=>{if(e.code==='ENOENT')return '';throw e;});
 if(patch)await db.exec(patch);
 await db.query("select set_config('fixture.owner_school',$1,false)",[id]);
 const write=async(action,page,input,revision,school=id)=>(await db.query('select public.schools_public_site_settings($1,$2,$3,$4,$5) as data',[school,action,page,input,revision])).rows[0].data;
 const read=async(slug,page)=>(await db.query('select public.schools_public_site_page($1,$2) as data',[slug,page])).rows[0].data;
 const jpg={jpeg_base64:'/9j/2Q==',alt:'Fixture school image'};
 const design={eyebrow:'Welcome',navigation_label:'Our Homepage',primary_label:'Explore',primary_page:'about',secondary_label:'Contact',secondary_page:'contact',artwork:'dawn',artwork_caption:'',brand_mark:'FS',footer_text:'Private draft marker',hero_image:jpg,logo_image:jpg};
 const home={title:'Shared design fixture',content:'Line one\nLine two',preset:'navy',sections:[{key:'welcome',text:'',heading:'Our story',icon:'book'},{key:'highlights',text:'Highlights copy',heading:'',icon:''}],design};
 let s=await write('save','home',home,0);assert.deepEqual(s.draft.home.design,design);assert.deepEqual(s.draft.home.sections,home.sections);
 assert.equal(await read('first-school','home'),null);
 for(const d of [{...design,primary_page:'https://example.test'},{...design,logo_image:{...jpg,jpeg_base64:'PHN2Zy8+'}},{...design,hero_image:{...jpg,alt:''}},{...design,brand_mark:'x'.repeat(13)}]){
  await assert.rejects(write('save','home',{...home,design:d},s.revision),/website|image|public|link/i);
 }
 await assert.rejects(write('save','home',home,0,other),/unavailable/);
 await assert.rejects(write('publish','home',{},0),/changed/);
 s=await write('publish','home',{},s.revision);
 await assert.rejects(write('enable',null,{},s.revision),/all six/);
 for(const page of ['about','branches','admissions','jobs','contact'])s=await write('publish',page,{},s.revision);
 s=await write('enable',null,{},s.revision);
 let live=await read('first-school','home');
 assert.equal(live.design.eyebrow,'Welcome');assert.equal(live.branding.brand_mark,'FS');
 assert.equal(live.branding.logo_image.jpeg_base64,jpg.jpeg_base64);assert.ok(!Object.hasOwn(live.design,'logo_image'));
 assert.equal(live.navigation.home,'Our Homepage');assert.equal(live.sections[0].heading,'Our story');
 assert.equal(await read('second-school','home'),null);
 let about=await read('first-school','about');assert.equal(about.branding.brand_mark,'FS');
 s=await write('save','home',{...home,title:'Unpublished replacement',design:{...design,footer_text:'Unpublished footer'}},s.revision);
 live=await read('first-school','home');assert.equal(live.title,home.title);assert.notEqual(live.branding.footer_text,'Unpublished footer');
 assert.equal((await read('first-school','about')).branding.footer_text,design.footer_text);
 await db.exec('set role anon');
 assert.equal((await read('first-school','about')).branding.brand_mark,'FS');
 await assert.rejects(write('read',null,{},null),/permission denied/);
 await assert.rejects(db.query("select schools_private.public_site_design_image('{}'::jsonb,48000)"),/permission denied/);
 await db.exec('reset role');
 console.log('Editable website: old/new payloads, bounded media, publication workflow, draft isolation and school scoping passed.');
} finally {await db.close();}
