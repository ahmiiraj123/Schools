# Schools admissions and enrolment

The Admissions page presents Enquiry → Applied → Interview → Accepted. Existing approved records appear as **Accepted** without rewriting stored history or altering the established state machine. Rejected and enrolled applications stay visible as completed history. Receptionists can handle intake and move applications through intake stages; only school managers can accept, reject or enrol.

Applicant and parent/guardian details are kept in a separate protected school-and-application table. The list never loads contact details. Authorized admissions staff can open a single application's contact information; only the school's admission managers can read or write educational history. Do not add health, safeguarding or identity documents to these fields. No upload is provided. Only changes and object identifiers are recorded in the school audit log, not contact or history text.

The selected branch scopes the page and fixes its new-application branch. An accepted applicant may only enrol into a real class in the same school **and** branch. Enrolment locks the application, generates the next available unique student number via the existing student workflow, and atomically records the application-to-student link. Old enrolled applications with no such link are not matched by name or converted.

An enrolment never creates an Auth user, sends an email, or links a guardian account. A manager can explicitly confirm a distinct address belongs to the student instead of their guardian; only then is that address copied to the private student profile. The owner may request a separate login invitation after enrolment, once the school onboarding Edge function, sender and dedicated site readiness are configured. The endpoint must independently verify the tenant, student, owner MFA and exact student contact email. A provider request is not confirmation of delivery. Guardian login remains the separate verified family workflow.

The migration is additive and expects the student profile workflow migration. Its fixture is rolled back; no actual school, student, guardian or email is created in CI.
