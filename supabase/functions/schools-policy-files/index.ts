import { createHandler } from "./handler.mjs";

Deno.serve(createHandler({
  supabaseUrl: Deno.env.get("SUPABASE_URL"),
  anonKey: Deno.env.get("SUPABASE_ANON_KEY"),
  serviceKey: Deno.env.get("SUPABASE_SERVICE_ROLE_KEY"),
  allowedOrigin: Deno.env.get("SCHOOLS_POLICY_ALLOWED_ORIGIN"),
}));
