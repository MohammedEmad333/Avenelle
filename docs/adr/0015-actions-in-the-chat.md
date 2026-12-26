# ADR 0015 — Actions handled in the chat

**Date:** 2026-12-26
**Status:** Proposed

## Context

ADR 0009 put every action behind a separate screen with four permission switches, a review step and single-use approvals. It assumed that proposals could come from an assistant. In practice each request came from the user's own typed message, and setting one reminder took about eight steps. The owner found it too complicated and asked for a simpler design.

## Decision

- Read requests on the phone from the user's typed message, with fixed English and Arabic patterns. Do not send matched requests to a model or the server.
- Save a complete note or reminder at once and show it as a card in the chat, with **Undo** and **Edit**. Both are local and reversible.
- Ask only for what is missing. An unclear time ("by 5pm", two times, a time already past) is asked for, never guessed.
- Open apps and websites only after one tap on a card that names the destination.
- Confirm before deleting a saved note or reminder from the list. **Undo** on a new card needs no confirmation.
- Show the reminder's title in its notification, except on a lock screen that hides private content, and use exact alarms when Android allows them. The title is therefore also kept in the app's private storage, outside the encrypted snapshot, until the reminder is shown or cancelled.
- Remove the in-app permission switches, the 60-second approvals and the action history. Android's own notification permission still applies and is requested with the first reminder.

If this is accepted, it replaces the review, approval, history, generic notification and inexact alarm parts of ADR 0009. The closed set of actions, account ownership, encrypted storage and narrow Android ports stay.

## Consequences

- Model output still cannot start an action. If a later version lets a model interpret requests, each interpreted action must wait for the user's confirmation, because the model may misread them.
- A misread phrase can save something unwanted. The card shows the exact text and time, and Undo removes it.
- There is no local audit trail. Existing history and permission choices are dropped the first time an account's notes or reminders change.
- The server keeps `/v1/actions/validate` for app versions that still use it. This version does not call it.

## References

- [Action architecture](../architecture/action-engine.md)
- [Action authorization](../security/action-authorization.md)
- [ADR 0009](0009-android-action-engine.md)
