import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
const {PGlite}=await import(process.env.PGLITE_MODULE||'@electric-sql/pglite');
const db=new PGlite();
try {
 await db.exec('create schema schools_private; create role anon; create role authenticated; create role service_role;');
 const path=new URL('../supabase/migrations/20261219011300_schools_payroll_attendance_estimate.sql',import.meta.url);
 const sql=(await readFile(path,'utf8').catch(e=>{if(e.code==='ENOENT')return '';throw e;})).split('create or replace function schools_private.monthly_salary_action')[0].replace(/^begin;\s*/i,'');
 await db.exec(sql);
 const run=async (input)=>(await db.query('select schools_private.monthly_attendance_preview($1::jsonb) as v',[JSON.stringify(input)])).rows[0].v;
 const mixed={basis:'monthly',rate_minor:3000000,unresolved_days:2,gross_minor:50000,deduction_minor:500,net_minor:49500,daily:[
  {status:'unrecorded',gross_minor:10000,deduction_minor:0,net_minor:10000},
  {status:'present',gross_minor:10000,deduction_minor:500,net_minor:9500},
  {status:'clock_in_open',gross_minor:10000,deduction_minor:0,net_minor:10000},
  {status:'paid_leave',gross_minor:10000,deduction_minor:0,net_minor:10000},
  {status:'clocked',gross_minor:10000,deduction_minor:0,net_minor:10000}
 ]};
 const adjusted=await run(mixed);assert.equal(adjusted.gross_minor,30000);assert.equal(adjusted.deduction_minor,500);assert.equal(adjusted.net_minor,29500);
 assert.equal(adjusted.daily[0].net_minor,0);assert.equal(adjusted.daily[2].pending_attendance,true);
 assert.equal(adjusted.daily[3].net_minor,10000);assert.equal(adjusted.unresolved_days,2);
 assert.equal((await run({...mixed,daily:[mixed.daily[0]]})).net_minor,0);
 const daily={...mixed,basis:'per_day'};
 assert.deepEqual(await run(daily),daily);
 const missing={basis:null,issue:'Salary not configured',daily:[]};assert.deepEqual(await run(missing),missing);
 const full=await readFile(path,'utf8');
 assert.equal(full.match(/monthly_attendance_preview\(schools_private\.monthly_salary_snapshot/g)?.length,2);
 assert.match(full,/if action='refresh' then\s*snap:=schools_private\.monthly_salary_snapshot/);
 console.log('Monthly estimate excludes unrecorded/open clocks, retains worked/paid leave, and only affects live list/detail.');
}finally{await db.close()}
