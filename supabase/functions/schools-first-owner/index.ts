import {createHandler} from './handler.mjs';

Deno.serve(createHandler({
 supabaseUrl:Deno.env.get('SUPABASE_URL'),
 anonKey:Deno.env.get('SUPABASE_ANON_KEY'),
 serviceKey:Deno.env.get('SUPABASE_SERVICE_ROLE_KEY'),
 origin:Deno.env.get('SCHOOLS_FIRST_OWNER_ORIGIN') ?? 'https://schools-workspace-live.pages.dev',
 redirectTo:Deno.env.get('SCHOOLS_FIRST_OWNER_REDIRECT'),
 sendingEnabled:Deno.env.get('SCHOOLS_FIRST_OWNER_INVITES_ENABLED')==='true',
}));
