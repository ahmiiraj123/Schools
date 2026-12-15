# Operational writes (v2)

Deploy after the Schools foundation. All writes are transactional and explicitly authorized against current tenant membership. Public RPC wrappers are SECURITY INVOKER; privileged implementation lives in the unexposed schools_private schema, with execute removed for anon. Keep this schema out of PostgREST exposed schemas. Ordinary clients still have no direct write grants. UUID boundaries and compound references keep linked rows inside one tenant.

## Bootstrap

A trusted database operator must verify the intended platform user's existing Supabase Auth identity before adding that UUID to schools_private.platform_operators out-of-band. Do not put role decisions in JWT user_metadata. Platform RPCs check both the private allowlist and actual Supabase JWT aal2. Use corresponding MFA enrolment/verification in the app or Supabase staging admin flows. No operator, school or student is seeded by this migration. The platform operator can list school metadata, create a pending school and initial branch with its existing owner user UUID, and activate or suspend it. An active tenant's existing owner can manage non-owner membership of already-existing Auth user UUIDs. Tenant staff do not need platform operator access. Confirm user identity outside this app until a verified invitation workflow exists.

## Authorizations
- Owner/principal/vice principal/administrator: add classes, enroll students, mark attendance, manage admissions; existing owner also manages membership.
- Receptionist: start and move admissions through enquiry/application/interview; only leadership/admin may approve or reject.
- Teacher: mark attendance only for a student in an assigned class with active teacher membership.
- Students and verified guardians: scoped read-only.
- Audit rows record timestamp, action, actor and target only (no names, contact information or medical notes). No client audit access or direct writes.

## Not yet implemented
Invitation delivery/verification UI, operator setup and MFA UI (must integrate Supabase MFA), role-customization and branch-level role scoping, owner transfer, staff-to-class and guardianship verification workflows, portal editing and recovery, roster imports, multiple attendance periods, fee and payroll or real money handling, assessment/exams, timetable, reports, alerts, files, retention, and go-live privacy and safeguarding review. Keep real school onboarding disabled until these critical controls and deployment verification are complete. For now guardians/teachers can be linked only by trusted database operators after verification. Tests use a disposable Postgres runner and mock claims, not live Supabase Auth.
