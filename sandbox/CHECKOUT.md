# Stripe sandbox Checkout draft

This branch does not have a deployed endpoint or a public card-payment toggle. Keep the Schools production UI and database unchanged.

- `stripe-adapter.mjs` calls Stripe's fixed API origin with an eight-second abort signal, a test secret, card-only payment mode, server-approved HTTPS return URLs and a quote-derived idempotency key. It releases the Stripe-hosted redirect only after persisting the returned test session ID.
- Webhook verification uses HMAC-SHA256 over the exact raw bytes, checks the timestamp within five minutes, accepts Stripe's v1 key rotation format, and re-fetches the paid test session before reconciliation.
- `supabase-adapter.mjs` wires the authenticated guardian client and backend client to separate RPCs. Client-submitted amounts are ignored. Authorization checks the active guardian's link to the billed student in the same school. The SQL fixture keeps quotes and receipts outside the live fee ledger and the migration tree.
- CI tests use synthetic PostgreSQL records, a signed raw fixture and fake Stripe responses. No credentials, account, migration, endpoint or charge is deployed here.

Before an isolated Stripe test: provision an explicitly non-production Supabase project, configure Stripe test secrets only server-side, pin the intended Stripe API version, supply a bounded raw-body HTTP endpoint and registered returns, and test with Stripe-hosted test data, including retries before/after binding. The service-role client must not inherit the browser JWT; the guardian client must not receive service privileges.

Before supporting production, design quote expiry, multiple payers, concurrent manual payments or refunds, amount changes, delayed settlement and exception handling. The sandbox receipt is not a real payment receipt and never updates the fee ledger.

[Checkout Sessions](https://docs.stripe.com/api/checkout/sessions/create) · [Stripe webhook signatures](https://docs.stripe.com/webhooks/signature) · [Stripe idempotency](https://docs.stripe.com/api/idempotent_requests) · [Supabase database functions](https://supabase.com/docs/guides/database/functions)
