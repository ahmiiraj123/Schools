import {createResultCardHandler} from "./handler.mjs";
Deno.serve(createResultCardHandler({
 supabaseUrl:Deno.env.get("SUPABASE_URL"),
 anonKey:Deno.env.get("SUPABASE_ANON_KEY"),
 serviceKey:Deno.env.get("SUPABASE_SERVICE_ROLE_KEY"),
 enabled:Deno.env.get("SCHOOLS_RESULT_CARDS_TRUSTED_OWNER_ENABLED")==="true",
}));
