# Schools authenticated pilot: launch checklist

## Implemented in this release
- Email/password sign-in for provisioned accounts, authenticator setup and challenges, school membership switching, and an MFA-protected platform operator workspace.
- School and first-branch setup, school activation/suspension, staff permissions, class roster, teacher assignment, verified guardian and student links, applications, enrolment and attendance.
- Subjects, clash-checked timetable, assignments, homework submissions, private feedback, exam results and controlled publication.
- Fee invoices, recording money received elsewhere, balances and receipt references. There is no online checkout.
- Library catalogue, copies, checkout/return; limited routes, stops and rider allocation; staff directory and leave; in-app announcements and acknowledgements; branch contact preferences.
- Platform plan catalogue and a school owner's own plan view. Plan assignment is manual and does not charge people or enforce commercial access.

## Before a school puts real records here
1. Confirm the production domain, school owner and first platform operator. Turn on authenticator MFA for the operator. Do not make a shared administrator password.
2. Configure an authorized email sender and verify invitation, password recovery and delivery using approved addresses. No permitted account should be able to select its own role.
3. Run a browser acceptance test with separate fictional school owner, teacher, guardian and student accounts. Confirm both the correct access and the denied cross-school access. Check suspension, MFA sign-out and archived records.
4. Agree the school's minimum student data, authorized staff, retention and deletion process. Verify backup and restore without introducing personal records; review accessibility, mobile use, incident notification and logs.
5. Treat the public sample-data preview and authenticated pilot separately. Do not upload real student documents, medical or safeguarding records to the pilot.

## Not enabled
Payroll, automated subscriptions/online card charging, outbound notifications, live vehicle location, advanced document/medical workflows, and the remaining operational modules in the full product proposal are not enabled. A membership plan is not a charge. A recorded fee payment represents money already received outside this app.

## Later additions delivered
- School calendar and linked academic progression decisions; report cards and private certificates; branch/term settings, visitor and inventory registers, manual payroll and private payslips, verified parent-teacher appointment requests and support tickets, hostel bed allocation, canteen menus, and the private document index.
- Account recovery is deployed. A live browser test used a short-lived fictional account and school to create a class, approve and enrol a fictional applicant, and record attendance. Both the temporary account and school were removed.
- The separate disposable Supabase Auth and Mailpit integration proved the invite/reset redirect and password replacement without sending any real mail. Hosted email delivery still needs an authorized production SMTP sender.
- Install support never caches signed-in data. Refunds record money already returned elsewhere. Nurse scheduling remains disabled for every school; it does not collect diagnoses, notes or attachments.
- Generic policy PDF transfer code is shipped with its switch off. It additionally needs a dedicated first-party origin and storage/broker setup; keep it off on the shared GitHub Pages origin. No files have been uploaded.

### Resume the current tab after browser reload

Keep browser restarts signed out by default. Enable same-tab reload only after Schools is served on a dedicated HTTPS origin that runs no other projects. Configure `sessionOrigin` to that exact origin in `school-config.js` and validate the live sign-in and logout flows. The shared GitHub Pages preview remains memory-only. Never reuse the authenticated Schools origin for unrelated content. Only the current short-lived access token is kept in tab session storage; no refresh token, password, or MFA code is stored, and role and MFA authorization are checked again on reload.
