# Shared public school website analytics

This is the backend contract only. It applies to the existing/shared school site only when the school is active, its canonical slug resolves, the site is enabled, and the requested page is published. Staging this migration does not start collecting analytics. A browser opt-in and an Owner view are separate release steps.

## Visitor opt-in

* Analytics are off by default. Make choice specific to the school, clear and reversible; never block school content or applications on consent. Do not call analytics until an explicit affirmative choice. Do not queue pre-consent actions or keep sending after withdrawal. Storing a simple preference for this site may be necessary to respect the choice; do not assign any visitor/session ID.
* Use the anonymous public key. Do not attach authentication, cookies, visitor tokens, page URLs/query strings/referrers, navigation history, entered form values, addresses, location or fingerprints. Do not poll; send at most one event per eligible action, and do not retry after an uncertain result.
* Call `schools_record_public_site_event(p_slug, p_page, p_event, p_analytics_consent, p_bucket, p_submission_confirmed)` with affirmative `p_analytics_consent: true`. It returns `{"accepted":true}` for an accepted increment, or false for unsupported input, unpublished/disabled sites/pages, or the school daily event ceiling. Do not block page use on any error. Only anonymous callers can execute it.
* Valid `p_page`: `home`, `about`, `branches`, `admissions`, `jobs`, `contact`.

| Event | Bucket | When |
| --- | --- | --- |
| `page_visit` | Omit | Once for a displayed, published page. Do not retroactively count prior browsing on consent. |
| `scroll` | `25`, `50`, `75`, `100` | Highest depth once per page at exit, only after actual scrolling. |
| `active_time` | `15-29s`, `30-59s`, `60s+` | Once per page; count only post-consent, visible, active time. Omit sessions under 15 seconds. |
| `section_view` | Actual published, fixed section key | Once per section reached; no section text, class name, or arbitrary headings. |
| `portal_visit` | Omit | Admissions/jobs only; verified intake interface actually becomes visible, not just an information page. |
| `application_start` | Omit | Admissions/jobs only; application starts. Never read any form field for analytics. |
| `application_submit` | Omit | Admissions/jobs only; a successful receipt is confirmed. Set `p_submission_confirmed:true` only for this event; omit otherwise. |

## Owner reporting and storage

`schools_public_site_analytics(p_school_id uuid, p_days int default 30)` is restricted to active entitled Owners of that school. It returns:

```json
{"from":"2026-12-18","to":"2026-12-19","time_zone":"UTC","metric_kind":"opted_in_browser_events","days":[{"date":"2026-12-18","events":[]},{"date":"2026-12-19","events":[{"page":"home","event":"page_visit","bucket":null,"count":2}]}]}
```

Use an inclusive 1–30 day UTC period. Counts are **opted-in browser events**, not unique visitors, verified submissions, or school application records. Anonymous callers can fabricate/repeat client events, and counts can be lower due to consent, transport failure, or the atomic ceiling of 2,500 accepted events per school per UTC day. Don't display these as a conversion rate for individual people.

No raw event row is retained. One counter row per school/UTC day occupies one of 30 revolving slots. Reports strictly exclude older days. The private daily prune job removes expired rows when `pg_cron` is available; confirm this job before enabling collection (schedule the same private cleanup with a trusted operator if necessary). No school can query other schools or raw counter tables through the client API. Coarse region/city is deliberately not implemented; there is no browser geolocation or implicit network location lookup.

## Release and checks

1. Apply the website settings/publication migration first.
2. Verify the analytics migration on a staging database and the private retention job, then verify the optional UI against synthetic data.
3. Confirm in the browser that declining or revoking consent produces no analytics calls. Re-check anonymous site publication and Owner tenant scope, and verify that an information-only page doesn't emit intake events.
