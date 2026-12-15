# Schools account invitation and password recovery

This feature does **not** enable open sign-up. Existing school users may request a password-reset email. An authorised Schools administrator provisions the account and invites its holder using Supabase Auth. School roles and membership links are managed separately in Schools.

## Supabase Auth setup

- Add the exact redirect URL `https://ahmiiraj123.github.io/Schools/account.html` in **Authentication → URL Configuration → Redirect URLs**. Do not use a wildcard for this flow.
- Keep the correct Schools site URL. Existing Supabase invitations that fall back to `https://ahmiiraj123.github.io/Schools/app.html` can also reach the callback via the same-origin fragment-only router.
- For an authorised operator sending invitations through the Supabase admin API, pass the account page as the exact redirect URL. The default Supabase `{{ .ConfirmationURL }}` email templates verify the email token with the provider, then redirect with an access token in the URL fragment. If custom one-time token templates are needed, use an exact account URL with only `#type=invite&token_hash={{ .TokenHash }}` or `#type=recovery&token_hash={{ .TokenHash }}`; never put the hash in the Pages query string. No such template change is required for the default flow.
- Production invitations and reset messages require a configured mail provider that can deliver to ordinary recipients. The default Supabase Auth email service is trial-oriented and restricts recipient addresses/delivery rate. Email delivery and provider-side password policy/MFA behavior must be verified separately with an approved test recipient. Do not email a user's password.
- If the Supabase origin or deployment domain changes, deliberately update the hardcoded callback/origin and CSP, and update the provider’s exact redirect allowlist. Do not accept callback destinations from URL parameters.

## Safety

The account page has no third-party assets or analytics, uses no-referrer/CSP, strips callback fragments on arrival, and never stores a password, reset token, or session in cookies or browser storage. It verifies the provider session then lets the user choose their own password. It attempts global sign-out after a successful update; existing access JWTs may remain valid until expiry under Supabase Auth. The UI avoids reporting whether a submitted email address belongs to an account or whether a message was actually delivered.

## Vendor references

- [Supabase password reset flow](https://supabase.com/docs/guides/auth/passwords#resetting-a-password)
- [Supabase template variables and implicit/token-hash flows](https://supabase.com/docs/guides/auth/auth-email-templates)
- [Supabase Auth REST semantics](https://github.com/supabase/auth/blob/master/README.md)

Test command: `node tests/account-recovery.mjs`. Fixtures use a mocked provider and never send mail or modify any account.
