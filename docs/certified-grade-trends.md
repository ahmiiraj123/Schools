# Certified grade trend review

**Entry point:** Performance → Grade trend review. This is a separate, opt-in staff preview, not an automatic student case or a published grade report.

A school Owner or Administrator chooses one school class and one subject, then selects 3–8 papers with official released results on different school dates within 120 days. They enter a shared rubric version and explicitly confirm comparable conditions. Each certification is audited; no existing exam is ever auto-grouped. The threshold is fixed at 15 percentage points for this first slice.

The preview shows the latest three certified papers in chronological order. A pupil qualifies only if all three current official marks are present and each score is lower than the one before, with at least a 15-point decline from first to third. Missing marks are never filled. Zero is excluded conservatively because the current result model cannot distinguish zero earned from zero used to record absence. Pupils are listed alphabetically, not by score or size of decline. Corrections update the preview because only currently published marks are read.

If a paper is removed, unpublished, rescheduled, or re-released on a different date, the series fails closed and no marks are shown. A manager can disable and replace the series after checking it. Disabling only changes certification metadata. No exams or result rows ever change. No follow-up case is created, ranked, or automatically sent.

**Permissions:** School Owners, Administrators, Principals, and Vice Principals can preview in their school. Only Owners and Administrators can certify or disable. Teachers need current assignment to the exact class and subject plus Exams and Attendance grants. Family accounts, unrelated users, and anonymous visitors cannot read or mutate anything. Certification records live in private RLS tables with no direct client grants. Nothing is exposed on public sites or report-card links.

**Release notes:** Apply `20261219172030_schools_certified_grade_trends.sql` before switching the workspace asset version. This slice has no dependency on the separate online homework migration; no live data or feature rollout is required to run the isolated tests. A paper can belong to only one active certified series, so it cannot generate duplicate review matches. Disabling a series releases its papers for a deliberate replacement. Broader decisions such as student-visible interventions, custom thresholds, direct case creation, or paper-based grading are out of scope.
