# Staff time

Active staff with an HR directory record can clock in and out for themselves. Supabase supplies timestamps; clients cannot submit a timestamp or clock on someone else's behalf. A staff member can have one open entry per school. Clock-out targets the exact entry, and retries reuse the same request UUID. A late retry does not affect the next shift.

Staff can read their own time entries. Owner, school administrator, and HR manager can read the school roster and completed entry times for payroll preparation. Logged actions do not contain locations, devices, biometrics, or payroll amounts.

There is no automatic clock-out, overnight rule, manual time correction, rounding, hours-to-pay conversion, payroll transfer, or collection of location. Ask the school operator to resolve an incorrect or orphaned entry through a separately audited correction workflow when implemented; do not edit production rows manually.
