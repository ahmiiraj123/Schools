import { createHandler } from "./handler.mjs";

const env = Deno.env;
const supabaseUrl = env.get("SUPABASE_URL");
// The dedicated production project can serve the exact Schools Pages host.
// The database's MFA checks, global switch, school allowlist and private bucket
// remain mandatory. All other projects still require an explicit origin.
const pagesPilot = "https://schools-workspace-live.pages.dev";
const isProduction = supabaseUrl === "https://rjtqpzdybheyvbobelml.supabase.co";
const allowedOrigin = env.get("SCHOOLS_POLICY_ALLOWED_ORIGIN") || (isProduction ? pagesPilot : null);

const unavailable = () => Response.json({ error: "Policy file transfers are not configured" }, {
  status: 503, headers: { "Cache-Control": "no-store" },
});
let handler: (request: Request) => Response | Promise<Response> = unavailable;
try {
  if (allowedOrigin) {
    const origin = new URL(allowedOrigin);
    const host = origin.hostname.toLowerCase();
    if (origin.protocol === "https:" && origin.origin === allowedOrigin &&
        (allowedOrigin === pagesPilot ? isProduction :
           !/(^|\.)(github\.io|githubusercontent\.com|pages\.dev)$/.test(host))) {
      handler = createHandler({
        supabaseUrl,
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
