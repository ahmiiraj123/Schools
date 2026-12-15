# External fee refunds

Use the refund action only after part or all of an existing payment was returned outside Schools. This is a ledger entry, not a payment instruction; it never contacts a processor, bank, or customer.

- Owner, school administrator, and accountant may record a refund. The underlying payment must be from the same active school.
- Seat the refund against the original payment ID. The total reported refunds can never exceed that payment, even if recorded concurrently.
- Send a new UUID for each refund intent, and reuse the same UUID and fields if retrying. The response is a non-secret refund reference, not an instruction to send money.
- Refund records are immutable and audited. Historical payments remain unchanged. The ledger shows gross returned as `refunded_minor`; `paid_minor` is net receipts, and a refund restores the amount owed on that invoice. Fee waivers, invoice credits, interest, and reversals are distinct and are not implemented here.
- Linked guardians may see their child's refund records including the short customer-visible reason. Record no sensitive or internal notes in this reason.
