# Action authorization

Only the signed-in user's own typed message or tap can start an action. Model output, server responses and voice transcripts in a voice conversation never do. A message is read on the phone by fixed patterns, and a matched request is not sent to a model or the server.

| Action | Authorization |
|---|---|
| Save a note or reminder | The typed request. The card shows exactly what was saved and offers Undo. |
| Open an app or website | A tap on a button beside the app name or full address. Apps with the same name also show their package. |
| Delete a saved item | A confirmation that shows its text. Undo on a new card needs none. |
| Show notifications | Android's own permission, requested with the first reminder. The title is hidden when the lock screen hides private content. |
| Exact reminder times | Android's own permission. Without it, reminders are still set but may be late. |

The engine belongs to one authenticated account and closes at sign-out, after which it refuses every call. Website addresses must be HTTPS without credentials or unusual ports, and are checked again by the Android side. App targets must be launchers that Android lists as visible at that moment. Browser and launcher handoffs do not verify that the page or app finished opening.

Notes and reminder titles are encrypted, kept on the device, and never become memory automatically. Native scheduler metadata contains account ID, reminder ID, timestamp, locale and status. It also holds the reminder's title until it is shown or cancelled. That copy is in the app's private storage, excluded from backups, but not separately encrypted. There is no action history. The native receiver claims a notification before posting and does not repeat an interrupted delivery.

Android declares scoped launcher visibility, notification permission, exact alarms and boot recovery. There is no shell, accessibility automation, deep-link scripting, filesystem, credential, or arbitrary Android intent interface.
