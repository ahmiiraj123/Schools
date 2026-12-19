import {createOnboardingInviteHandler} from './handler.mjs';
Deno.serve(createOnboardingInviteHandler({
 supabaseUrl:Deno.env.get('SUPABASE_URL'),
 anonKey:Deno.env.get('SUPABASE_ANON_KEY'),
 serviceKey:Deno.env.get('SUPABASE_SERVICE_ROLE_KEY'),
 sendingEnabled:Deno.env.get('SCHOOLS_ONBOARDING_INVITES_ENABLED')==='true',
 authCallbackReady:Deno.env.get('SCHOOLS_ONBOARDING_CALLBACK_READY')==='true',
 hiringStage:{
  enabled:Deno.env.get('SCHOOLS_VERIFIED_HIRING_FIXTURE_ENABLED')==='true',
  callbackReady:Deno.env.get('SCHOOLS_VERIFIED_HIRING_FIXTURE_CALLBACK_READY')==='true',
  origin:Deno.env.get('SCHOOLS_VERIFIED_HIRING_FIXTURE_ORIGIN'),
  project:Deno.env.get('SCHOOLS_VERIFIED_HIRING_FIXTURE_SUPABASE_URL'),
 },
}));
