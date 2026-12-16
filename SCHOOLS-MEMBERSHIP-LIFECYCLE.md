# Schools membership rollout

1. Apply the additive schema migration first. Existing dates, assignments and data are unchanged. The server enforcement switch is **off** by default, and the new gate always reports actual eligibility so the new UI can render the plan selector during the compatibility window.
2. Deploy and verify the new owner-only plan selector and platform approval screen. Confirm each live school that should retain access has an effective assignment. Do not auto-assign any plan. Use synthetic rows in the transaction-only fixture; run from psql after migration.
3. Enable enforcement separately as the database deployment role after rollout approval/verification:

```sql
begin;
update schools_private.membership_enforcement set enabled=true where singleton;
commit;
```

The server then checks current UTC dates at query time, including after the user has already signed in. This covers restrictive authenticated policies on current school_id-bearing RLS tables and the shared role guard used by school-data RPCs and signed policy-file generation. School identity/plan onboarding still uses its separate verified membership path. Existing previously signed document URLs are bounded by their existing TTL, not revocable through this switch; payment service-role webhooks are not school-user entrypoints. Review new tables/RPCs for entitlement checks.

Emergency rollback without altering plan/account data:

```sql
begin;
update schools_private.membership_enforcement set enabled=false where singleton;
commit;
```

The UI gate itself is deliberately still strict after that rollback. Roll the UI back separately only if needed to restore legacy workspace access. Date bounds remain end-exclusive. Ending is immediate; upgrading rewrites the same assignment snapshot with its existing start/end dates, keeping history in the audit log. Plans and requests do not create charges or send emails.


Each school can only start one membership per UTC calendar month, even if the earlier membership was ended. An upgrade keeps the existing date range; a new membership can start the following month. Existing historical and scheduled rows are not rewritten.
