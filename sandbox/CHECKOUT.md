# Non-activatable checkout draft

The JavaScript protocol compares a signature-verified sandbox event and a freshly fetched paid test session to a trusted persisted quote. The SQL fixture implements tenant-scoped quotes, test session binding, and transactional test receipts. It is deliberately kept outside the Supabase migration tree and has no deploy job.

- A signed-in parent needs an active membership and a guardian link to the student named on the invoice, in that same school. Other roles cannot quote. The RPC gets amount and currency from the fee balance, not the request. Only one draft quote per school/invoice is supported.
- Only the backend service role can bind a test session or reconcile a matching sandbox payment. Reconciliation locks the quote; constraints prevent multiple receipts for the same quote, event, session or intent. Receipt creation never changes invoices, existing payments, refunds or balances.
- The SQL smoke test runs in a temporary PostgreSQL CI service with synthetic schema fixtures. It is not a live Supabase or Stripe test.

Required before any sandbox activation: wire the Stripe SDK and scoped Supabase adapters, verify Stripe credentials and webhook destination in an isolated project, add create-session idempotency and recovery for missing bindings, and exercise real test deliveries. Before designing any production rollout, also handle quote expiry, multiple payers, manual payments or refund races, balance changes, delayed settlement and operational exception review. Do not route production or student data into this prototype. No actual account, price setup, provider call, charge, migration or deployment is included.

[Stripe Checkout fulfillment](https://docs.stripe.com/checkout/fulfillment) · [Stripe webhook signatures](https://docs.stripe.com/webhooks/signature) · [Supabase database functions](https://supabase.com/docs/guides/database/functions)
