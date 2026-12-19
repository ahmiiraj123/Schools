import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
const {PGlite}=await import(process.env.PGLITE_MODULE||'@electric-sql/pglite');
const db=new PGlite(),id='evt_fixture_receipt',ts=1797680000;
try{
 await db.exec('create schema schools_private;create role anon;create role authenticated;create role service_role;');
 const path=new URL('../supabase/migrations/20261219012300_schools_membership_test_webhook_receipts.sql',import.meta.url);
 await db.exec(await readFile(path,'utf8'));
 const write=(event=id,type='invoice.paid',stripeObject='in_fixture_receipt')=>
  db.query('select public.schools_record_membership_test_stripe_event($1,$2,$3,$4) as did_insert',[event,type,ts,stripeObject]);
 await db.exec('set role anon');await assert.rejects(write(),/permission denied/);
 await db.exec('set role authenticated');await assert.rejects(write(),/permission denied/);
 await db.exec('set role service_role');
 assert.equal((await write()).rows[0].did_insert,true);
 assert.equal((await write()).rows[0].did_insert,false);
 assert.equal((await write(id,'invoice.payment_failed','in_other')).rows[0].did_insert,false);
 await assert.rejects(write('evt_live_checkout','checkout.session.completed','cs_live_fixture'),/check constraint/);
 await assert.rejects(write('evt_bad_type','payment_intent.created','in_fixture'),/check constraint/);
 await assert.rejects(db.query('select * from schools_private.membership_stripe_test_receipts'),/permission denied/);
 await db.exec('reset role');
 const rows=(await db.query('select event_id,event_type,stripe_created,stripe_object_id from schools_private.membership_stripe_test_receipts')).rows;
 assert.deepEqual(rows,[{event_id:id,event_type:'invoice.paid',stripe_created:ts,stripe_object_id:'in_fixture_receipt'}]);
 console.log('Sandbox receipt SQL verified service-only inserts, durable idempotency, exact object types, and no caller-side reads.');
}finally{await db.close();}
