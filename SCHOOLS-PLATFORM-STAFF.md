# Platform school access

Only a platform operator in a verified AAL2 session can list or manage staff membership metadata. The existing operator authorization remains the source of truth. Staff scope is the selected school and excludes family roles and any student, health, finance or other operational record content.

- **Assign first owner:** while a school is pending or active, enter the exact email of a single confirmed, enabled existing account. Nothing is emailed. Only a school with no active owner can use this action. It never removes or replaces an active owner. Provisioning an entirely new school still uses its existing flow.
- **Review staff:** first-page active owner comes first. List contains staff access roles and associated account email only. Page size is capped at 51. Suspended schools can be reviewed but not changed here.
- **Change staff access:** enable or disable an existing non-owner staff role in that specific school. It neither creates an account nor adds a new role. Reactivation requires the account still be confirmed and enabled. Ordinary school staff management and family verification remain separate.
- Each real action appends an audit entry under the platform operator. Repeating an unchanged request does not write an extra entry. Staff cannot directly edit or delete the protected audit history. No email is added to audit entries.

Verify these flows using disposable fixture users and schools before activating the controls in production; do not test on real accounts. The migration only adds functions and does not change any memberships.
