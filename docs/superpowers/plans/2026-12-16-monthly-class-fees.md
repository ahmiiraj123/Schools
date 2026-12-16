# Monthly class fees implementation plan

**Goal:** Bill enrolled students once each month at their class rate, including full fees for new students enrolling mid-month. Show bill, payment, method and history.

**Design:** Use the existing fee ledger. Version class rates by start month. Generate only the current school month, with a database uniqueness constraint per student and month. A move after billing changes the next bill, not an issued bill. Extras are per student, explicitly entered by finance staff, and applied as separate line items to the next unissued month, in the same currency. Never collect funds or change historical records.

1. Write and run disposable SQL tests for mid-month enrollment, reruns, class transfer, add-ons, student privacy and existing receipts.
2. Add rate and add-on tables, ledger metadata, an authorized monthly runner and a scheduled job. Reuse all existing receipt and refund logic.
3. Add class rate settings and a paginated, filterable monthly view with history for students. Test with the overall workspace suite before releasing; configure no real rates or add-ons.
