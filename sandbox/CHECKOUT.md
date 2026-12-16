# Non-activatable checkout draft

The module compares a verified sandbox event and a freshly fetched session to a trusted persisted quote. A successful comparison is not a finalized payment and must never be written to the existing ledger without reconciliation.

Required before activation: verify payer with Supabase Auth and a server-scoped invoice query (verified guardian of the billed child or approved same-school payer); derive currency and balance server-side; lock or reserve each invoice and persist amount, currency and exact provider session mapping without trusting request data. Use Stripe idempotency for creation. Verify raw signature with Stripe SDK and persist unique event/session/intent IDs transactionally while locking the invoice. If the remaining balance has changed, route settlement to manual exception review, never silently overpay, double-credit or issue a refund. Test concurrent manual receipts, expiry, retries, webhook reordering and provider settlement. No network endpoint, provider configuration, deployment, account, charge or existing fee behavior is included.

See [Stripe Checkout fulfillment](https://docs.stripe.com/checkout/fulfillment) and [webhook signatures](https://docs.stripe.com/webhooks/signature).
