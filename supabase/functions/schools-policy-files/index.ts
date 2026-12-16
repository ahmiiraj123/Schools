import { createHandler } from "./handler.mjs";

const env = Deno.env;
const allowedOrigin = env.get("SCHOOLS_POLICY_ALLOWED_ORIGIN");
const unavailable = () => Response.json({ error: "Policy file transfers are not configured" }, {
  status: 503, headers: { "Cache-Control": "no-store" },
});
let handler: (request: Request) => Response | Promise<Response> = unavailable;
try {
  if (allowedOrigin) {
    const origin = new URL(allowedOrigin);
    const host = origin.hostname.toLowerCase();
    if (origin.protocol === "https:" && origin.origin === allowedOrigin &&
        !/(^|\.)(github\.io|githubusercontent\.com)$/.test(host)) {
      handler = createHandler({
        supabaseUrl: env.get("SUPABASE_URL"),
        anonKey: env.get("SUPABASE_ANON_KEY"),
        serviceKey: env.get("SUPABASE_SERVICE_ROLE_KEY"),
        allowedOrigin,
      });
    }
  }
} catch {
  // No credential or configuration details in responses.
}
Deno.serve(handler);
