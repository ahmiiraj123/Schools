# Schools operations
These authenticated PostgREST endpoints work with the Schools foundation. Reuse the signed-in user's access token; never use a service-role key in the app. Always select the active tenant explicitly (school_id), including in POST bodies, and clear displayed data when switching tenant or signing out.

| Action | Request | Access |
|---|---|---|
| List notices | GET school_announcements?school_id=eq.ID&order=published_at.desc,id.desc&limit=50 | Active members see notices for their active role and all-school notices. Leadership sees all in the selected school. |
| Publish | POST school_announcements with school_id,title,body,audience; null audience = entire school | Owner, principal, vice principal, administrator |
| My reads | GET school_announcement_receipts?school_id=eq.ID | Own receipts only |
| Mark read | POST school_announcement_receipts with school_id,announcement_id | For a notice readable by the requester. Duplicate 23505 means already acknowledged. |
| Read settings | GET school_branch_preferences?school_id=eq.ID | Active school members |
| Add preferences | POST school_branch_preferences with school_id,branch_id,public_label,contact_email | Owner or administrator |
| Edit preferences | PATCH school_branch_preferences?school_id=eq.ID&branch_id=eq.ID with public_label,contact_email only | Owner or administrator |

All path examples are relative to /rest/v1/. Render titles and bodies as plain text; they may include user-entered markup. Only expose branch office contact info, not personal details. Use return=representation or verify the returned rows before saying that a save succeeded. Retry acknowledgement only on transient failures, not permission failures. No direct edit or delete of published notices. Delivery is in-app only; no email/SMS/push, scheduling, class-specific targeting, verified read tracking by an administrator, moderation, or general settings editor in this release.
