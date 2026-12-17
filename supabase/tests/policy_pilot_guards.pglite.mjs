const {PGlite}=await import(process.env.PGLITE_MODULE||'@electric-sql/pglite');
import {readFileSync} from 'node:fs';
import assert from 'node:assert/strict';
const db=new PGlite();
for(const f of ['tests/auth_stub.sql','migrations/20261215231700_schools_foundation.sql','tests/auth_jwt_stub.sql','migrations/20261215234200_schools_operational_writes.sql','migrations/20261215234300_schools_staff_links.sql','migrations/20261215235800_schools_academic_settings.sql','tests/storage_stub.sql','migrations/20261216000040_schools_private_documents.sql','tests/policy_files_stub.sql','migrations/20261216000100_schools_policy_files.sql','migrations/20261216000437_schools_policy_file_statuses.sql'])await db.exec(readFileSync(new URL('../'+f,import.meta.url),'utf8').replace(/^\\set.*$/gm,''));
await db.exec(readFileSync(new URL('../migrations/20261217045000_schools_policy_file_pilot_guards.sql',import.meta.url),'utf8'));
const actor='00000000-0000-0000-0000-000000000051', yes='00000000-0000-0000-0000-000000000052', no='00000000-0000-0000-0000-000000000053';
await db.exec(`
insert into auth.users(id) values ('${actor}');
insert into public.schools(id,name,slug,status) values ('${yes}','Enabled A','enabled-a','active'),('${no}','Disabled B','disabled-b','active');
insert into public.school_memberships values ('${yes}','${actor}','owner',true),('${no}','${actor}','owner',true);
insert into storage.buckets values ('schools-private-documents',false,5242880,array['application/pdf']);
update schools_private.policy_file_switch set enabled=true;
insert into schools_private.policy_file_school_access values ('${yes}');
set role authenticated;
select set_config('request.jwt.claim.sub','${actor}',false),set_config('request.jwt.claims','{"aal":"aal1"}',false);
`);
for(const rpc of [`schools_policy_file_availability('${yes}')`,`schools_policy_file_statuses('${yes}',array['${yes}'::uuid])`,`schools_policy_file_access('${yes}','${yes}','upload')`]){
 await assert.rejects(db.query('select public.'+rpc),{code:'42501'});
}
await db.exec(`select set_config('request.jwt.claims','{"aal":"aal2"}',false)`);
const result=await db.query(`select public.schools_policy_file_availability('${yes}') as sample_a,public.schools_policy_file_availability('${no}') as sample_b`);
assert.deepEqual(result.rows,[{sample_a:true,sample_b:false}]);
await assert.rejects(db.query(`select public.schools_policy_file_access('${no}','${yes}','upload')`),{code:'42501'});
await db.close();console.log('AAL2 required for every operation; readiness is restricted to the opt-in school.');
