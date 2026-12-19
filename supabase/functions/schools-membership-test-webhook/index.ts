import {createMembershipTestWebhookHandler} from './handler.mjs';

const origin=Deno.env.get('SUPABASE_URL')??'';
const service=Deno.env.get('SUPABASE_SERVICE_ROLE_KEY');
const enabled=Deno.env.get('SCHOOLS_MEMBERSHIP_TEST_WEBHOOK_ENABLED')==='true';
const mode=Deno.env.get('SCHOOLS_MEMBERSHIP_STRIPE_MODE');
const secret=Deno.env.get('SCHOOLS_MEMBERSHIP_TEST_STRIPE_WEBHOOK_SECRET');
const stableOrigin=(value:string)=>{
 try{const u=new URL(value);return u.protocol==='https:'&&u.origin===value;}catch{return false;}
};
Deno.serve(createMembershipTestWebhookHandler({
 enabled:enabled&&stableOrigin(origin)&&!!service,
 mode,secret,
 record:async (row:{event_id:string;event_type:string;stripe_created:number;stripe_object_id:string})=>{
  const result=await fetch(origin+'/rest/v1/rpc/schools_record_membership_test_stripe_event',{
   method:'POST',redirect:'error',signal:AbortSignal.timeout(8000),headers:{
    apikey:service!,authorization:'Bearer '+service,'content-type':'application/json'
   },body:JSON.stringify({p_event_id:row.event_id,p_event_type:row.event_type,p_stripe_created:row.stripe_created,
     p_stripe_object_id:row.stripe_object_id})
  });
  if(!result.ok)throw Error('Receipt is not available');
  const stored:unknown=await result.json();
  if(typeof stored!=='boolean')throw Error('Unexpected receipt response');
  return stored;
 },
}));
