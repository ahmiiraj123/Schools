# International billing implementation plan

**Goal:** Give each school its own country, local currency, issuer details, and currency-matched bank instructions, without changing old bills or moving money.

1. Verify currency-aware integer money, especially JPY and KWD, and PK/GB/US bank form presets with tests.
2. Store school-specific billing and MFA-protected per-currency bank profiles. Preserve legacy GBP bank settings and existing invoices. Add a read-only invoice document endpoint with stable reference and scoped access.
3. Let families print or save an invoice even without bank settings, and print a matching bank slip only if configured and unpaid. Use browser printing for local-language support. Keep statutory tax/e-invoicing and actual online payments out of scope.
4. Validate the change on disposable database fixtures and verify deployed code. Do not change any real school settings or receipts.
