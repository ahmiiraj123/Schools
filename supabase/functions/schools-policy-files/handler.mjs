const LIMIT = 5 * 1024 * 1024;
const BUCKET = "schools-private-documents";
const UUID = /^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$/;
const SHA = /^[0-9a-f]{64}$/;
const baseHeaders = { "cache-control": "private, no-store", "x-content-type-options": "nosniff" };

async function readBounded(stream, max) {
  if (!stream) throw new Error("missing body");
  const reader = stream.getReader();
  const chunks = [];
  let total = 0;
  try {
    while (true) {
      const { done, value } = await reader.read();
      if (done) break;
      total += value.byteLength;
      if (total > max) {
        await reader.cancel();
        throw new RangeError("size limit");
      }
      chunks.push(value);
    }
  } finally {
    reader.releaseLock();
  }
  const output = new Uint8Array(total);
  let offset = 0;
  for (const x of chunks) { output.set(x, offset); offset += x.byteLength; }
  return output;
}

async function digest(bytes) {
  return Array.from(new Uint8Array(await crypto.subtle.digest("SHA-256", bytes)),
    b => b.toString(16).padStart(2, "0")).join("");
}

export function createHandler({ supabaseUrl, anonKey, serviceKey, allowedOrigin, fetcher = fetch }) {
  if (!supabaseUrl || !anonKey || !serviceKey || !allowedOrigin) throw new Error("Missing policy file service configuration");
  const sb = new URL(supabaseUrl);
  const allowed = new URL(allowedOrigin);
  if (sb.protocol !== "https:" || allowed.protocol !== "https:" || allowed.origin !== allowedOrigin) {
    throw new Error("Invalid closed configuration");
  }
  const root = sb.origin;
  const serverHeaders = { apikey: serviceKey, authorization: "Bearer " + serviceKey };
  const send = (body, status, headers = {}) => new Response(body === null ? null : JSON.stringify(body), {
    status, headers: { ...baseHeaders, "content-type": "application/json", ...headers }
  });
  return async function handle(req) {
    const origin = req.headers.get("origin");
    if (origin !== allowedOrigin) return send({ error: "Origin not permitted" }, 403);
    const cors = {
      "access-control-allow-origin": allowedOrigin, "vary": "Origin",
      "access-control-allow-headers": "authorization, apikey, content-type",
      "access-control-allow-methods": "POST, OPTIONS"
    };
    const error = (message, status) => send({error:message}, status, cors);
    if (req.method === "OPTIONS") return send(null, 204, cors);
    if (req.method !== "POST") return error("Use POST", 405);
    const authorization = req.headers.get("authorization") || "";
    if (!/^Bearer [A-Za-z0-9._~-]+$/.test(authorization) || authorization === serverHeaders.authorization) return error("Sign-in required", 401);
    const userHeaders = { apikey: anonKey, authorization };
    let actor, input, file, action;
    try {
      const auth = await fetcher(root + "/auth/v1/user", {headers: userHeaders});
      if (!auth.ok) return error("Sign-in required", 401);
      actor = await auth.json();
      if (!actor?.id || !UUID.test(actor.id)) return error("Sign-in required", 401);
      const type = req.headers.get("content-type") || "";
      if (type.startsWith("multipart/form-data;")) {
        const bytes = await readBounded(req.body, LIMIT + 65536);
        const data = await new Response(bytes,{headers:{"content-type":type}}).formData();
        if (data.getAll("file").length !== 1 || data.getAll("schoolId").length !== 1 ||
            data.getAll("documentId").length !== 1 || data.getAll("action").length !== 1) return error("Invalid upload form",400);
        action = data.get("action");
        if (action !== "upload") return error("Invalid upload action",400);
        input = {schoolId:data.get("schoolId"),documentId:data.get("documentId")};
        file = data.get("file");
        if (!(file instanceof Blob) || file.type !== "application/pdf" || file.size > LIMIT || file.size < 8) return error("Use a PDF no larger than 5 MiB", 400);
      } else if (type.startsWith("application/json")) {
        const body = await readBounded(req.body, 4096);
        input = JSON.parse(new TextDecoder().decode(body));
        action = input?.action;
        if (action !== "download") return error("Invalid download action",400);
      } else return error("Unsupported request type", 415);
    } catch (e) {
      return error(e instanceof RangeError ? "File exceeds size limit" : "Request could not be read", e instanceof RangeError ? 413 : 400);
    }
    if (typeof input.schoolId !== "string" || typeof input.documentId !== "string" || !UUID.test(input.schoolId) || !UUID.test(input.documentId)) return error("Document not available",404);
    const key = input.schoolId + "/" + input.documentId + ".pdf";
    const args = {p_school_id:input.schoolId,p_document_id:input.documentId};
    const rpc = (name, data, headers) => fetcher(root + "/rest/v1/rpc/" + name, {
      method:"POST",headers:{...headers,"content-type":"application/json"},body:JSON.stringify(data)
    });
    try {
      const decision = await rpc("schools_policy_file_access",{...args,p_action:action},userHeaders);
      if (!decision.ok) return error("Policy file not available",403);
      const rows = await decision.json();
      if (!Array.isArray(rows) || rows.length !== 1 || rows[0]?.object_key !== key) return error("Policy file not available",403);
      const url = root + "/storage/v1/object/" + BUCKET + "/" + key;
      if (action === "upload") {
        const bytes = new Uint8Array(await file.arrayBuffer());
        const view = new TextDecoder("latin1").decode(bytes);
        if (!view.startsWith("%PDF-") || !view.trimEnd().endsWith("%%EOF")) return error("Not a recognised PDF",400);
        const sha = await digest(bytes);
        const result = await fetcher(url,{method:"POST",headers:{...serverHeaders,"content-type":"application/pdf","x-upsert":"false"},body:bytes});
        if (!result.ok) return error("File was not saved; existing files cannot be replaced",result.status === 409 ? 409 : 503);
        const complete = await rpc("schools_finalize_policy_file",{
          ...args,p_actor_user_id:actor.id,p_file_bytes:bytes.byteLength,p_sha256:sha
        },serverHeaders);
        if (!complete.ok) return error("File transfer not confirmed; contact the school administrator",503);
        return send({stored:true,sizeBytes:bytes.byteLength},201,cors);
      }
      const expected = rows[0];
      if (!Number.isInteger(expected.file_bytes) || expected.file_bytes < 8 || expected.file_bytes > LIMIT || !SHA.test(expected.sha256 || "")) return error("File verification failed",409);
      const fileResponse = await fetcher(root + "/storage/v1/object/authenticated/" + BUCKET + "/" + key,{headers:serverHeaders});
      if (!fileResponse.ok) return error("File unavailable",404);
      const bytes = await readBounded(fileResponse.body,LIMIT);
      if (bytes.byteLength !== expected.file_bytes || await digest(bytes) !== expected.sha256) return error("File verification failed",409);
      return new Response(bytes,{status:200,headers:{...baseHeaders,...cors,
        "content-type":"application/pdf","content-disposition":'attachment; filename="school-policy.pdf"',
        "content-security-policy":"sandbox","x-frame-options":"DENY"}});
    } catch {
      return error("File service temporarily unavailable",503);
    }
  };
}
