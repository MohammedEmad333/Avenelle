# Action authorization

Permissions default off and are scoped to the authenticated account. Only the user-facing switches can select them. Android notification permission is checked independently of the app preference. A missing or disabled launcher, rejected notification permission, unsupported destination, and incomplete result surface as explicit outcomes.

The approval screen shows the operation and exact arguments. Its positive button authorizes the immutable proposal object held by that account's engine. Proposal IDs and approval state live in memory for up to 60 seconds. Execution consumes the approval before reaching the port. A different object or engine cannot use it. Leaving the foreground, closing the screen, signing out, and capability revocation invalidate outstanding approvals. The backend validation response is never an approval. Model output is not an execution or permission input.

The client records execution intent before external handoff. Unknown or interrupted outcomes remain uncertain and require user inspection before a new request. Browser and launcher handoffs do not verify page load or foreground visibility. The native reminder receiver claims a notification before posting and retains interrupted delivery status without repeating it.

The audit keeps only the capability identifier, timestamps, approval and execution states, result code and failure class. Content, package identifiers, URLs, reminder titles and tokens are excluded from the history. Notes and reminder labels are separately encrypted and never automatically become memory. Native scheduler metadata contains account ID, reminder ID, timestamp, locale and status. The server validates only the explicit handoff target and rate-limits authenticated requests. Its request logs exclude the payload.

Android declares scoped launcher visibility, notification permission and boot recovery. The registry has no shell, accessibility automation, deep-link scripting, filesystem, credential, or arbitrary Android intent interface.
