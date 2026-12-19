import {createMembershipTestCheckoutHandler} from './handler.mjs';

Deno.serve(createMembershipTestCheckoutHandler({
 supabaseUrl:Deno.env.get('SUPABASE_URL'),
 anonKey:Deno.env.get('SUPABASE_ANON_KEY'),
 serviceKey:Deno.env.get('SUPABASE_SERVICE_ROLE_KEY'),
 origin:Deno.env.get('SCHOOLS_MEMBERSHIP_TEST_ORIGIN'),
 enabled:Deno.env.get('SCHOOLS_MEMBERSHIP_STRIPE_MODE')==='test'&&
  Deno.env.get('SCHOOLS_MEMBERSHIP_TEST_CHECKOUT_ENABLED')==='true',
 stripeTestKey:Deno.env.get('SCHOOLS_MEMBERSHIP_STRIPE_TEST_KEY'),
}));
