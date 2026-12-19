# Student follow-ups: attendance slice

Start at **Performance → Student follow-ups**. The first release candidate is intentionally attendance-only. A pupil is shown when the current class has a recorded absence on at least two distinct school-local dates in the last 30 days (today plus 29 days). Only completed, published lesson registers that contain the pupil in the frozen roster qualify. Unmarked, excused, unpublished and future lessons do not qualify. There is no student ranking, automated outreach, intervention recommendation, or disclosure to family accounts.

A current class teacher with Attendance access can assign a follow-up to themselves and close their own follow-up with a brief outcome. School managers can assign themselves or an eligible teacher linked to the class, and close cases for their school. Other teachers see the evidence in their own class but not an assigned colleague’s outcome. Closing does not write attendance, trigger messages or hide any lessons. A new absence date can re-open eligibility after a case is completed; a duplicate concurrent open case is rejected. Resolved records remain private; the list includes recent completed cases for 90 days.

The migration creates a private RLS-enabled table with no direct client grants and only three authenticated, school-pinned RPCs. No role or enrollment records are changed. Apply the migration before bumping the workspace asset version for a live rollout.

## Not included yet

- **Missed homework:** Online submission tables tell us who submitted, but ordinary homework does not snapshot the intended students when published. A current class roster cannot establish an obligation for newcomers, class moves or unpublished edits. Quiz eligibility has its own snapshots and is not interchangeable with homework. Before adding a missing-homework flag, snapshot eligible students at publication or require an explicit teacher-confirmed non-submission. Paper assignments must not be inferred from missing uploads.
- **Falling marks:** Published results are available, but exam groups are named collections, not explicitly comparable assessment series. Normalize scores only within teacher-approved comparable sets (same subject, level and rubric) before surfacing trends; keep draft marks entirely out.
- No intervention escalation, notification or per-action permission changes are added by this slice.
