# Private document metadata and Storage design

The index accepts document titles, generic categories and expected extensions only. Every new row is **draft metadata**, never a claim a file exists. School owner/administrator can register, list and archive. The owner alone can export up to 500 metadata rows and view role-change audit history for their own active tenant. Export is printed JSON by default; do not add CSV without formula-injection defenses. Exports append an audit event. Archive changes metadata state only and never deletes anything.

The private schema is never exposed through PostgREST. Roles receive no direct table grants. Do not enter names, student files, safeguarding/medical data or credentials in this module. Do not enable a file upload control yet.

## Storage gates (not enabled)
- Provision a dedicated **private** bucket named schools-private-documents via Storage API/dashboard only when the broker is ready, configured for safe MIME types and tight limits. It is intentionally not provisioned by this migration.
- Restrictive Storage policy blocks direct authenticated/anonymous operations on this identifier even if another policy is permissive. No public bucket, no signed URLs or uploaded content are created.
- A future audited broker (server-only secret) must validate JWT, allowed tenant/document role, lifecycle and size, then resolve the object key server-side as school UUID/document UUID, not user-provided path/name. Never store secrets in the client.
- Start in quarantine. Check magic bytes and malware scan, restrict types, sanitize downloads, use short-lived signed URLs only for authorized active requests; no object overwrite or browser trust. Record audit events and establish retention/deletion and backup/incident procedures first.
- Deployment checks need real Storage API tests for denied access with both anon and authenticated clients, expiry and policies on a staging bucket. The SQL CI tests a disposable Storage schema simulation and files no content.
