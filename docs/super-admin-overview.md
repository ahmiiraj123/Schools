# Super Admin read-only overview

Both RPCs use the existing private platform allowlist and require an MFA session at AAL2. A school owner, staff member or parent does not gain platform access through their school role. The RPCs neither grant access nor write records.

- `schools_super_admin_overview()` gives authoritative counts of all schools by status, and a breakdown of up to the 50 newest schools. `total_count` describes all schools; `returned_count` describes the breakdown. Active staff counts distinct users with an active staff membership in that school, and the student count is a count of roster records. Neither includes profiles or identifiers.
- `schools_super_admin_activity(p_school_id, p_limit, p_offset)` gives operational events in reverse time order, with event ID as a deterministic tie-breaker. All three args are optional; the result defaults to 25 and caps at 100 rows. The caller may request 51 and render the first 50 to determine whether to offer a next page.
- History returns only event ID, school ID/name, action and timestamp. It allows school lifecycle, academic calendar configuration, branch/settings and plan events. Staff activation/deactivation collapse the role into a generic action. The allowlist excludes student, document, bank and finance records, actor/target/subject IDs and contact details.
- Offset pagination can shift if new events are added while viewing history; refresh to return to the newest events.

The fixture uses a disposable PostgreSQL service. No real student records, accounts or tokens belong in it.
