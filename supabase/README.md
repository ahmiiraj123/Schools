# Schools database foundation (v1)

This is a **read-only authenticated foundation**, not permission to onboard a real school. It separates tenant IDs using composite foreign keys; RLS uses active membership and active school status. Anonymous clients can call the readiness RPC only. Student-specific records are limited to school leadership/admin, the assigned teacher, the active student account, or a verified linked parent. Admissions are restricted to leadership and reception. The branch and class directories contain labels only and are visible to active members. No service role secret belongs in source or frontend.

## Bootstrap and onboarding (staging)
1. Apply the versioned migration through Supabase migration tooling to the dedicated Schools database only.
2. Check that the Data API exposes public but not schools_private, and invoke GET /rest/v1/rpc/schools_readiness with its publishable key. It returns only { "schema_version": 1 }.
3. Until a secure admin workflow exists, only authorized operators using the database owner may create a tenant/branch and set tenant status to active, after authorization. Use the Supabase Auth dashboard invitation workflow for synthetic test staff, confirm invite/auth identity, then explicitly provision a membership against the verified auth.users ID with the exact tenant and role. Never copy role information from user-editable metadata. Do not create live accounts from this public demo.
4. Keep authenticated UI separate from demo. Use the project's Supabase Auth and list GET /rest/v1/schools?select=id,name,slug with the user's real access token; it only lists active authorized schools.
5. Link guardians and teacher assignments only from a trusted workflow after verification. To revoke access, set the specific membership inactive or suspend the school. A private operator table is reserved; it intentionally provides no data access through the public API.

## Testing and limits
The CI suite uses isolated PostgreSQL and a tiny mock of Supabase's auth.uid() to exercise database policy behavior; it does not verify live Auth, PostgREST, email or real onboarding. Before accepting sensitive data, implement audited write workflows, staff MFA, scoped access review, incident response, secure document storage, backup testing and retention appropriate to the applicable jurisdiction. As of v1, there are no public write grants, clinical/safeguarding records, billing, operational alerts, or payment handling. No sample records are emitted by the migration.
