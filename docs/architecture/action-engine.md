# Android Action Engine

The Action Engine is independent of inference providers, voice and the avatar. It recognizes supported English and Arabic commands at the chat composer. The Android review screen collects missing inputs and renders proposals. The planner uses a bounded set of command patterns. General chat continues through the existing conversation stream. The first-party planner and native ports can be replaced without changing authorization.

| Capability | Required permission | Execution and verification |
|---|---|---|
| Discover and open apps | Installed apps | Query visible launchers, let the user select the component, then confirm it. Requery immediately before launching. A successful result means Android accepted the handoff. |
| Open HTTPS | HTTPS links | Validate the explicit destination, display it verbatim, and hand the URI to Android. A successful result means an activity accepted the intent. |
| Create, list, search, edit or delete notes | Private notes | Commit an account-owned encrypted snapshot. Confirm changes and deletion. Reads work offline within an already authenticated session. |
| Create, list, edit or cancel reminders | Reminder notifications | Persist an account-owned reminder ID and UTC instant. Register or cancel an inexact alarm and display the scheduler status. Reminders use generic notifications with the private label available only inside the app. |

The registry defines exact input keys and types, output type, risk, confirmation, availability, platform, permission and timeout. Read-only capabilities use direct consent. Reversible actions require single-use approval. Permanent local note deletion is sensitive and requires explicit review. The assistant planner cannot request deletion.

The backend authenticates and validates app and HTTPS proposals before Android displays approval. It returns the authenticated account and the validated fields. It never dispatches an intent or receives notes or reminder labels. Direct user-selected actions can be reviewed and run offline. The Android action screen receives narrow structured results. Approved assistant actions can return a summarized outcome to the conversation UI.

The action store uses its own Android Keystore key and a private atomic snapshot per account. It contains notes, permission preferences, reminder titles and a capped history. The native reminder scheduler persists minimal metadata and uses an immutable PendingIntent with one identity per account and reminder. Reboot and process start rearm existing pending alerts. The local time selected at scheduling becomes a UTC instant. Nonexistent local wall times are rejected. During the repeated hour at the end of daylight saving time, Android/Dart uses its platform-selected offset and the review shows the resulting zone.

Reminders are inexact and may arrive late under Doze or battery management. A posted status confirms that Android accepted the notification, and user settings can still suppress its display. Force-stop, vendor background restrictions, and delayed reboot broadcasts can postpone delivery until the next launch. Recovery never reruns app launches or opens URLs. [Android alarm timing](https://developer.android.com/develop/background-work/services/alarms)
