import {careersHandler} from './handler.mjs';

const dbUrl=Deno.env.get('SUPABASE_URL')||'';
const key=Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')||'';
const env={
 CAREERS_PUBLIC_ORIGINS:Deno.env.get('CAREERS_PUBLIC_ORIGINS'),
 TURNSTILE_SECRET_KEY:Deno.env.get('TURNSTILE_SECRET_KEY'),
 CAREERS_TURNSTILE_SITE_KEY:Deno.env.get('CAREERS_TURNSTILE_SITE_KEY')
};

async function database(school:string,action:string,input:Record<string,unknown>){
 if(!dbUrl||!key)throw Error('Database configuration missing');
 const result=await fetch(new URL('/rest/v1/rpc/schools_public_careers',dbUrl),{
  method:'POST',
  headers:{apikey:key,Authorization:'Bearer '+key,'Content-Type':'application/json'},
  body:JSON.stringify({p_school_slug:school,p_action:action,p_input:input}),
  signal:AbortSignal.timeout(10_000)
 });
 const body=await result.json();
 if(!result.ok)throw Object.assign(Error('Careers service failed'),{code:body?.code});
 return body;
}
async function verify(token:string,secret:string){
 const result=await fetch('https://challenges.cloudflare.com/turnstile/v0/siteverify',{
  method:'POST',body:new URLSearchParams({response:token,secret}),signal:AbortSignal.timeout(6_000)
 });
 if(!result.ok)throw Error('Verification provider unavailable');
 return result.json();
}

Deno.serve(careersHandler({env,database,verify}));
