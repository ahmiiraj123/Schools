# Staged school-owner staff invitations

This is not deployed and does not create Auth users or send mail. It must not be merged into an automatic deployment pipeline without review.

## Contract

- `schools_assert_staff_inviter(p_school_id)`: call with the owner's own authenticated JWT. Returns that actor UUID only if the actor is an active Owner of this active school and the session is AAL2.
- `schools_prepare_staff_invite(p_actor,p_school_id,p_email,p_role)`: service role only. Pass the attested actor returned by the previous RPC, never a client-supplied actor. It locks and rechecks the targeted school and owner, validates a fixed staff-only allowlist, rejects duplicate pending invitations, rate-limits per school, and returns a short-lived token only to the server. It neither looks up the invitee's account nor alters school membership.
- `schools_list_staff_invites(p_school_id,p_limit,p_offset)` and `schools_revoke_staff_invite(p_school_id,p_invite_id)`: AAL2 school Owner only. List is redacted and offset-paginated; revoke scrubs the email.
- `schools_accept_staff_invite(p_token)`: subject must already be signed in with the matching verified email. It locks and validates the active school, inviter and invite, consumes the token, and inserts the staff membership in the same transaction. Existing active memberships are not modified. Existing suspended roles cannot be reactivated through an invitation. Owner, Parent, Student and Platform roles are intentionally not supported; there is no roster or guardian association.

## Before enabling

The staged handler must serve the exact `https://schools-workspace-live.pages.dev` browser origin and send only a fragment-bearing `/account#staff-invite=...` acceptance URL. Do not expose tokens in owner UI, query parameters, logs, analytics, response bodies or browser persistence. Integrators must remove the fragment from the address promptly after reading it; do not automatically accept before user consents.

A provider needs a verified sender, tested production SMTP or equivalent transactional routing, exact allowlisted return URL, per-request owner approval before delivery, and a separately reviewed invitation-only Auth setup to cover staff who do not already have accounts. Do not enable public registration. Existing accounts can sign in and accept only with the matching verified email. Take care that links survive expected email provider behavior; verify a real mailbox and both Auth paths before turning on transport. The success response means accepted by a provider for delivery, not inbox delivery. Account creation, SMTP signing keys, final sending adapter, real-mail approvals, callback screen and cleanup scheduling are not configured here.

Keep `enabled` and `authBootstrapReady` false until those dependencies are independently proven in an isolated project. Periodically purge or redact expired invite addresses; this migration redacts at completion, revoke or the next invite by the same school, but installs no background job. Synthetic SQL and fake transport tests never contact real accounts or send email.
