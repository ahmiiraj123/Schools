import {handler} from './handler.mjs';
Deno.serve(handler({
 url:Deno.env.get('SUPABASE_URL'),service:Deno.env.get('SUPABASE_SERVICE_ROLE_KEY'),
 school:Deno.env.get('SCHOOLS_PUBLIC_ADMISSIONS_SCHOOL_ID'),
 siteKey:Deno.env.get('SCHOOLS_PUBLIC_ADMISSIONS_SITE_KEY'),secret:Deno.env.get('SCHOOLS_PUBLIC_ADMISSIONS_TURNSTILE_SECRET')
}));
