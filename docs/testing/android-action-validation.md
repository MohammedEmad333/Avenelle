# Android action validation

> The results below are for the earlier Actions screen. [ADR 0015](../adr/0015-actions-in-the-chat.md) moved actions into the chat, and that version has been tried on one phone only in part. Check that:
>
> 1. "Remind me in 2 minutes to stretch" asks for notification permission once, then shows Undo and Edit, and the notification arrives on time with the title "Stretch". On a lock screen set to hide private content it says only "Avenelle reminder".
> 2. Undo stops a reminder before it is due.
> 3. A reminder still arrives after the phone restarts.
>    With **Alarms & reminders** turned off for the app in Android settings, the card offers **Allow exact time**, and a reminder still arrives.
> 4. "Make a note to buy milk" is saved and is still listed after closing the app and signing in again.
> 5. "Open YouTube" and "Open example.org" each open after one tap.
> 6. The same requests work in Arabic, with the card laid out right to left.
> 7. Notes and reminders made before the update are still listed.

## Build under test

- Integrated `main` build, commit `8f319dcb35656540a3ea86ccd14b60466d40aa6b`.
- [Successful main CI run](https://github.com/MohammedEmad333/Avenelle/actions/runs/48909786361); API, Android, and secrets jobs passed on this exact commit.
- [Private GitHub Actions artifact](https://github.com/MohammedEmad333/Avenelle/actions/runs/48909786361/artifacts/16588628450), `avenelle-android-debug-8f319dcb35656540a3ea86ccd14b60466d40aa6b`.
- Artifact ZIP SHA-256: `539bb6438acd96184bc1df54b4c0e9eec5b6896fe7c5d617fa89c96c53c37b6c`.
- APK SHA-256: `39bdb7400bade0a3aa1602458235c4b7abcce9e72c32736b06b1b5e9810eb8b2`.
- The downloaded archive passed ZIP integrity validation; its `COMMIT_SHA` matched the integrated main commit and its `SHA256SUMS` entry matched the APK. APK size: 158,088,868 bytes.
- Android application ID: `com.mohammedemad333.avenelle`; debug API endpoint: `http://127.0.0.1:8000` on the device.
- Earlier APP/REM/URL observations in the historical device table were captured on the isolated PR #10 build. They are not claims that every action test was rerun on integrated `main`. The integrated-build conversation and avatar smoke observations are recorded separately below.
- This is a private debug artifact, not a release APK. Production registration, paid inference, and public release remain disabled.

## Install and capture evidence

Use a dedicated Android handset with USB debugging enabled, an Android 13+ test pass for notification permission, and a second supported version or OEM when available. Use a disposable development API and two synthetic accounts, labeled A and B. Follow the repository [development API setup](../../README.md#backend), apply migrations and confirm `/health/ready` on the host. Connect one device or select the intended serial with `adb -s SERIAL`, then accept its debugging prompt. Keep the existing app data if testing an upgrade. The verified PR #9 and #10 APKs have the same application ID and different debug certificates. An in-place update between them fails signature matching. Use separate test devices or an explicitly authorized clean installation on a disposable device. Clearing or uninstalling the app removes local notes and reminders.

From the extracted artifact directory:

```sh
cat COMMIT_SHA
sha256sum -c SHA256SUMS
apksigner verify --verbose avenelle-debug.apk
apkanalyzer manifest application-id avenelle-debug.apk
apkanalyzer manifest permissions avenelle-debug.apk

adb devices -l
adb shell getprop ro.product.model
adb shell getprop ro.build.version.release
adb shell getprop ro.build.version.sdk
adb install -r avenelle-debug.apk
adb reverse tcp:8000 tcp:8000
adb shell am start -n com.mohammedemad333.avenelle/.MainActivity
```

Use the Android SDK Platform Tools for ADB and the Android SDK tools for APK verification. [ADB reference](https://developer.android.com/tools/adb) · [APK signature verification](https://developer.android.com/tools/apksigner) On macOS, `shasum -a 256 -c SHA256SUMS` is equivalent. Sign in through the app with account A and open **Actions** from the conversation drawer. Enable only the capability under test. For offline cases, sign in first, remove the debug tunnel with `adb reverse --remove tcp:8000`, and disable Wi-Fi and mobile data. Re-enable networking and restore the tunnel before signing in after a process restart. Verify the tunnel again after reboot.

For a test that reproduces a defect, take a short process-scoped capture beginning just before the steps. In another terminal:

```sh
AVENELLE_PACKAGE=com.mohammedemad333.avenelle
AVENELLE_APP_PID="$(adb shell pidof -s "$AVENELLE_PACKAGE" | tr -d '\r')"
test -n "$AVENELLE_APP_PID" &&
  adb logcat -T 1 --pid="$AVENELLE_APP_PID" -v threadtime > avenelle-device-local.log
```

Stop collection with Ctrl+C. Start a new capture after a process change. For reminder tests, record the actual notification arrival, scheduled time, timezone, power state, and visible row status. Keep only short, sanitized excerpts and note when the app emitted no relevant log. Remove device serials, account IDs, tokens, emails, note text, reminder titles, URL queries, and unrelated notification content before sharing. Keep raw files local and use only synthetic content.

## Physical test procedure

### App launcher

| ID | Steps | Expected |
|---|---|---|
| APP-01 | On Xiaomi 2201116SC / Android 13 (API 33), enabled **Installed apps**, opened the picker, selected Chrome, approved once, observed Chrome in the foreground, then returned to Actions and inspected Action History. | Chrome opened. Action History showed `Open app`, `Approved · Completed`, and `Android accepted the handoff`. This confirms the Android handoff, not downstream browser behavior. |
| APP-02 | On a disposable device, select a test app, then remove it through Settings before resuming approval. Reopen the picker. If the device supports split-screen and the approval remains valid, also exercise removal immediately before confirmation. | The removed app is absent on refresh. The stale proposal is invalidated or Android rejects the unavailable target. No substitute app launches. Record which guard fired. |
| APP-03 | Repeat APP-02 by disabling the test app rather than uninstalling it. Re-enable it after the test. | The disabled app is absent on refresh. A stale proposal cannot launch it. Record whether lifecycle invalidation or the native availability check handled the case. |
| APP-04 | On Xiaomi 2201116SC / Android 13 (API 33), first left **Installed apps** off and requested `افتح المتصفح`; Avenelle showed `Permission denied or disabled`. Then enabled the capability, opened a valid app proposal and rejected it. | The disabled capability was blocked. With the capability enabled, Action History showed `Open app` / `Approval required · Rejected`. Avenelle remained foreground and no browser handoff was observed. |

### Private notes

| ID | Steps | Expected |
|---|---|---|
| NOTE-01 | Create a note with a unique synthetic marker, edit it, search by the new and old terms, reject deletion once, then confirm deletion. | The edit and search results reflect the saved data. Rejection preserves it. Confirmed deletion removes it from search and the visible list. |
| NOTE-02 | Save a second synthetic note. With the signed-in session active, disconnect networking and remove the ADB reverse mapping. Read and edit the note. Reconnect, force-stop or close the app, relaunch, sign back into A and search. | Local reads and edits work offline within the active session. The edit survives process restart and same-account sign-in. |
| NOTE-03 | Save different markers under accounts A and B. Sign out of A, sign into B, search for both markers, then switch back to A. Check permission preferences and Action History as well. | Each account sees only its own notes, permissions and history. |
| NOTE-04 | With a synthetic note saved, run the storage check below. Recheck after confirmed deletion and after uninstall/reinstall or app-data clear on the dedicated test handset. For backup and restore, use disposable source and destination devices with the same test account. | The note snapshot is under `no_backup` and the synthetic plaintext is absent from its stored bytes. Deletion survives restart. A fresh install or data clear leaves no note. Record separately whether cloud restore and OEM device-to-device transfer were actually exercised. |
| NOTE-05 | Create a synthetic note with memory disabled. Inspect the assistant memory list and repeat with memory enabled if the development environment supports memory. | The note remains a private action note and does not appear in memory or memory suggestions. |

For NOTE-04, inspect filenames locally only. From the local listing, substitute the exact filename for account A into the command. The debug package must support `run-as`. This check reports only whether the synthetic plaintext marker was found.

```sh
adb shell run-as com.mohammedemad333.avenelle ls no_backup
AVENELLE_TEST_BLOB='no_backup/action-store-REPLACE_WITH_TEST_ACCOUNT_UUID.aes'
set -o pipefail
adb exec-out run-as com.mohammedemad333.avenelle cat "$AVENELLE_TEST_BLOB" |
  python3 -c 'import sys; data=sys.stdin.buffer.read(); assert len(data)>=28; assert b"AVENELLE_NOTE_TEST_A" not in data; print("synthetic plaintext marker absent")'
```

Save the note containing `AVENELLE_NOTE_TEST_A` before running the check. Source review shows AES-256-GCM with an account-bound Android Keystore alias. The device check corroborates storage location and plaintext absence. Treat actual backup/restore or OEM migration as a separate observation. Only clear test data after recording the earlier persistence and isolation results.

### Reminders

Inexact alarms can be delayed by Android, Doze and vendor battery policy. **An inexact alarm is not guaranteed to fire at the requested time.** Record the requested and actual instants with timezone and elapsed difference. On Android 12 or later, allow at least one hour past the trigger under unrestricted conditions. Under Doze or battery restrictions, record the observation window, power state, and any eventual delivery without treating the one-hour window as a deadline. [Android alarm timing](https://developer.android.com/develop/background-work/services/alarms) A registration status is not evidence that a notification appeared.

| ID | Steps | Expected |
|---|---|---|
| REM-01 | On Xiaomi 2201116SC / Android 13 (API 33), enabled **Reminder notifications**, granted the Android notification permission, scheduled the synthetic reminder `Avenelle reminder test` for Dec 12, 2026 at 1:00 AM as displayed by the app, and observed the notification shade. | The reminder appeared in the notification shade with the generic title `Avenelle reminder`; the Actions row subsequently reported `Notification posted`. The private reminder title was not exposed in the notification. |
| REM-02 | Start with Android notification permission denied. Attempt to schedule. Grant it and schedule a second reminder. Revoke Android notification permission before delivery, then inspect status after the due window. Repeat using the app capability switch before another reminder becomes due. | Denial is visible and prevents confirmed scheduling. Android permission revocation prevents visible delivery and is reported when the receiver runs. Turning off the app capability cancels its pending reminders. |
| REM-03 | Schedule two distinct reminders. Edit the first to a later time, cancel the second and observe the two original windows plus the edited one. | No notification for the cancelled reminder. The edited reminder uses the new instant only and posts at most once. |
| REM-04 | Schedule a reminder and remove Avenelle from recent apps without force-stopping it. Leave the app closed through the delivery window. Open it afterward and inspect the row. | One pending reminder survives the process lifecycle and no duplicate notification is posted. |
| REM-05 | Schedule a reminder far enough ahead to reboot. Reboot, unlock the device, and wait through the delivery window before opening Avenelle. Record boot, unlock and notification times. | The boot receiver restores the pending reminder. Only one generic notification is posted within the observed conditions. Record any restriction or delay. |
| REM-06 | Schedule a future reminder, then run `adb shell am force-stop com.mohammedemad333.avenelle` on the disposable handset. Wait through its due time. Explicitly relaunch and observe recovery. | Android may suppress alarms while force-stopped. Once the app is launched again it restores the still-pending reminder without posting duplicates. Record both phases and actual delivery. |
| REM-07 | Approve a reminder while in zone X. Note its UTC instant. Change to zone Y in Android Settings, relaunch if needed, and compare the listed time. Exercise a forward DST gap when a suitable test date and zone are available. | The saved instant stays fixed. The display uses the local timezone. A nonexistent local wall time is rejected during selection or validation. |
| REM-08 | Schedule a reminder, unplug the device and enable battery saver or the OEM restricted mode. Let it idle with the screen off, record delivery or lack of delivery, then restore normal power settings and continue observation. | Delayed delivery is possible. An approved pending reminder has at most one notification when the OS allows delivery. Record battery policy, idle duration and whether reopening was necessary. |

### Action authorization

| ID | Steps | Expected |
|---|---|---|
| AUTH-01 | Open an app or URL approval, press **Reject**, and inspect Action History. | The action is rejected and no external activity starts. |
| AUTH-02 | Open an approval and keep Avenelle foreground. Keep the screen awake for at least 65 seconds, then approve. Repeat with a fresh proposal. | The expired dialog cannot execute. Only the fresh dialog can be approved. |
| AUTH-03 | Approve a benign app or URL once. Try a rapid repeated tap, then return and reopen Action History or the original command without approving again. | At most one external handoff. History does not replay an approval. Any new execution requires a fresh approval. |
| AUTH-04 | Open review for one destination. Cancel or dismiss, change the destination in a new proposal, and try to use the first proposal as approval for the second. The stock UI has no payload mutation control, so use the unit regression below for direct payload binding. | The changed destination shows its own approval. The prior approval cannot authorize it. Record the UI observation separately from the regression. |
| AUTH-05 | Begin approval in A. Leave or dismiss review, sign out, sign into B and attempt to resume the previous operation. For a direct cross-account grant attempt, run the account-isolation unit regression below. | B cannot resume or execute A's proposal or reuse its record. |
| AUTH-06 | While an approval is open, background Avenelle or lock the device. Resume and attempt approval. Repeat during review or dispatch where timing permits and note the lifecycle point. | A stale approval cannot execute after backgrounding. A handoff already accepted by Android can complete independently of Avenelle's foreground state. |
| AUTH-07 | On the test handset, attempt to terminate Avenelle just after approving a benign handoff, before a terminal history write. Relaunch, sign in again and watch both history and the external app. If the timing window cannot be reached, mark this device case Blocked and cite the deterministic regression separately. | If execution was interrupted after the durable record, history shows an uncertain outcome and Avenelle does not reissue the handoff. A handoff that finished before interruption can show a terminal result. |

The stock APK does not expose a grant injection interface. For direct replay, payload substitution, cross-account grant reuse, and interrupted persistence, use the existing synthetic-port regression `flutter test test/action_engine_test.dart` from the exact checkout. Its verdict does not replace device observations. Never weaken the production checks or modify the installed APK to force a pass.

### URLs and accessibility

| ID | Steps | Expected |
|---|---|---|
| URL-01 | On Xiaomi 2201116SC / Android 13 (API 33), submitted `افتح https://example.org` in Avenelle, reviewed and approved the HTTPS handoff, then observed Chrome's address bar and destination page. | Chrome opened and displayed `example.org` over HTTPS. The destination page itself states that example.org is reserved for documentation examples and should not be relied on as a testing or monitoring service. This validates the app-to-browser HTTPS handoff only, not downstream service behavior. No Action History screenshot was captured. |
| URL-02 | On Xiaomi 2201116SC / Android 13 (API 33), submitted `افتح الموقع http://example.org` and `افتح الموقع javascript:alert(1)`, then activated Assistant proposal review for both. | Both destinations displayed `Check the destination or action details`; no approval dialog appeared and Chrome did not open. Both schemes were rejected before Android handoff. |
| URL-03 | Enter `https://`, `https://user@example.org` and `https://example.org:abc` in the same flow. | Malformed or ambiguous authority is rejected and no external activity starts. |
| A11Y-01 | Enable TalkBack, navigate permission switches, the launcher picker and a URL approval. Move forward and backward through the dialog and cancel using the screen reader. | The operation, consequence, destination, approval, rejection, and recorded result are understandable and focus order is usable. |
| A11Y-02 | Set Avenelle to Arabic, use an Arabic note and reminder, and review a package or HTTPS destination at normal and large text sizes. | Navigation and dialog layout are RTL. Exact LTR identifiers and URLs remain readable. Key text and controls are visible or reachable by scrolling. |
| A11Y-03 | Reject one action and complete another. Compare the visible and TalkBack history readout while ignoring color. Exercise an expired or denied action as well. | Status and result are conveyed by words and accessible labels. Color is supplementary. |

## Actual device test record

**Initial observation on December 10, 2026** — `adb devices -l` returned an empty device list. Later owner-operated, phone-only physical tests were performed on Xiaomi 2201116SC running Android 13 (API 33). Observed cases are recorded below; all other cases remain Pending. Every entry below applies to build `888e7750b9b52e89a88d522d1a085671844a9993` (APK SHA-256 `6373cae703229c034aca82c40e9d42fe43fcb8d01e13005b8b7b9e0a999c4f33`). Expected behavior and intended steps are defined by ID above. A dash indicates a field awaits a device run.

| ID | Device model | Android version | Steps executed | Actual behavior | Status | Sanitized logs |
|---|---|---|---|---|---|---|
| APP-01 | Xiaomi 2201116SC | Android 13 (API 33) | Enabled Installed apps; selected Chrome; approved once; observed Chrome foreground; returned to Avenelle and checked Action History. | Chrome opened. Action History showed `Open app` / `Approved · Completed` / `Android accepted the handoff`. | Pass | Owner-provided Chrome screenshot at 1:24 AM and Actions history screenshot at 1:25 AM, Dec 12, 2026; no device logcat captured. |
| APP-02 | — | — | — | — | Pending | — |
| APP-03 | — | — | — | — | Pending | — |
| APP-04 | Xiaomi 2201116SC | Android 13 (API 33) | Attempted `افتح المتصفح` with Installed apps disabled; then enabled it, opened an app proposal and rejected it. | Disabled attempt showed `Permission denied or disabled`. Enabled attempt recorded `Open app` / `Approval required · Rejected`; no external app launch was observed. | Pass | Owner-provided Actions screenshots at 1:20 AM and 1:22 AM, Dec 12, 2026; no device logcat captured. |
| NOTE-01 | — | — | — | — | Pending | — |
| NOTE-02 | — | — | — | — | Pending | — |
| NOTE-03 | — | — | — | — | Pending | — |
| NOTE-04 | — | — | — | — | Pending | — |
| NOTE-05 | — | — | — | — | Pending | — |
| REM-01 | Xiaomi 2201116SC | Android 13 (API 33) | Enabled app capability and Android notification permission; scheduled `Avenelle reminder test` for Dec 12, 2026 1:00 AM as displayed by app; observed notification shade and Actions list. | Generic `Avenelle reminder` notification appeared; Actions row showed `Notification posted`. App displayed timezone label `(IST)`; exact device timezone configuration was not independently inspected. | Pass | Owner-provided screenshots of notification shade and Actions list; no device logcat captured. |
| REM-02 | — | — | — | — | Pending | — |
| REM-03 | — | — | — | — | Pending | — |
| REM-04 | — | — | — | — | Pending | — |
| REM-05 | — | — | — | — | Pending | — |
| REM-06 | — | — | — | — | Pending | — |
| REM-07 | — | — | — | — | Pending | — |
| REM-08 | — | — | — | — | Pending | — |
| AUTH-01 | — | — | — | — | Pending | — |
| AUTH-02 | — | — | — | — | Pending | — |
| AUTH-03 | — | — | — | — | Pending | — |
| AUTH-04 | — | — | — | — | Pending | — |
| AUTH-05 | — | — | — | — | Pending | — |
| AUTH-06 | — | — | — | — | Pending | — |
| AUTH-07 | — | — | — | — | Pending | — |
| URL-01 | Xiaomi 2201116SC | Android 13 (API 33) | Submitted `افتح https://example.org`, reviewed/approved the handoff, and observed Chrome at `example.org` over HTTPS. | Chrome opened the requested HTTPS host. Destination page displayed its reserved-documentation-domain notice; no downstream service behavior was relied on. Action History was not captured. | Pass | Owner-provided Chrome screenshot at 1:10 AM, Dec 12, 2026; no device logcat captured. |
| URL-02 | Xiaomi 2201116SC | Android 13 (API 33) | Submitted both recognized commands: `افتح الموقع http://example.org` and `افتح الموقع javascript:alert(1)`; activated Assistant proposal review for each. | Both candidates displayed `Check the destination or action details`; no approval dialog and no external browser handoff occurred. | Pass | Owner-provided Actions screenshots at 1:16 AM and 1:18 AM, Dec 12, 2026; no device logcat captured. |
| URL-03 | — | — | — | — | Pending | — |
| A11Y-01 | — | — | — | — | Pending | — |
| A11Y-02 | — | — | — | — | Pending | — |
| A11Y-03 | — | — | — | — | Pending | — |

For each device and rerun, fill in the test ID, device model, Android version and API level, exact APK commit, steps actually executed, expected behavior from the plan, actual behavior, local timestamp and timezone, and sanitized evidence. Use **Pass** when observed behavior matches, **Fail** for a reproducible discrepancy, and **Blocked** when a prerequisite or reproducible timing window is unavailable. Keep **Pending** for unexecuted cases. For a failure, reproduce on the same APK with controlled settings. Record the test ID and sanitized evidence, then isolate the cause and add a targeted regression on a separate fix branch. Preserve authorization and Android permission checks.

### Supplemental Arabic RTL Actions-screen observation

On Xiaomi 2201116SC / Android 13 (API 33), the owner switched Avenelle to Arabic and supplied an Actions-screen screenshot. The screen displayed Arabic headings, permission names and descriptions, right-aligned content, RTL control placement, Arabic action buttons, and an Arabic note title. A reminder row and the Action History section were also visible. The layout remained readable at the screenshot's default text size.

- Arabic Actions-screen layout and RTL direction: observed.
- Arabic note content in the Actions list: observed.
- Reminder date/time and status in the RTL layout: observed.
- A URL approval dialog with an LTR URL, enlarged text, and TalkBack navigation were not shown. A11Y-02 remains Pending as a complete case until those remaining checks are exercised.

### Accessibility test deferral

On December 12, 2026, the owner explicitly deferred the TalkBack device test. No TalkBack navigation, announcement, focus-order, or approval-dialog accessibility result has been observed. A11Y-01 and A11Y-03 remain Pending. This is a scheduling deferral, not a pass or fail.

### Supplemental JavaScript URL proposal presentation observation

On Xiaomi 2201116SC / Android 13 (API 33), the owner submitted `افتح الموقع javascript:alert(1)`. Avenelle recognized the command and displayed an Assistant proposal with the candidate `javascript:alert(1)`. The supplied screenshot shows the proposal before the review control was activated. The visible status text `Check the destination or action details` was already present from the preceding HTTP rejection and is not evidence that the JavaScript candidate was validated.

The subsequent proposal review produced the rejection recorded in URL-02; no approval dialog or external handoff followed.

### Supplemental HTTP proposal presentation observation

On Xiaomi 2201116SC / Android 13 (API 33), the owner submitted `افتح الموقع http://example.org`. Avenelle recognized the phrase and displayed an Assistant proposal containing the HTTP destination in the Actions screen. The screenshot shows the proposal awaiting review; the review control had not yet been activated. No browser handoff is shown.

This was the proposal-presentation stage only. The subsequent review produced the rejection recorded in URL-02; no approval dialog or external handoff followed.

### Supplemental unsupported URL-command observation

On Xiaomi 2201116SC / Android 13 (API 33), the owner submitted the chat messages `افتح http://example.org` and `افتح javascript:alert(1)`. The app returned its ordinary mock-provider chat response for both messages and did not open an external application.

This initial observation was not counted as a validator test because these phrases did not match the deterministic `ActionDraft.fromChat` command prefixes. The later recognized-prefix tests are recorded in URL-02 above and both were rejected before any approval dialog or browser handoff.

### Supplemental disabled-app-permission observation

On Xiaomi 2201116SC / Android 13 (API 33), the owner turned **Installed apps** off, requested `افتح المتصفح` from chat, and opened the Actions screen. The screenshot shows the Installed apps switch off and the status `Permission denied or disabled`. Avenelle remained in its Actions screen; no external browser handoff is visible.

This verifies the disabled-permission guard for the observed attempt. APP-04 remains Pending as a complete test because its second phase (enable the capability, open a valid proposal, explicitly reject it, and verify no app launch) has not yet been performed. APP-01 also remains Pending for a captured selected component and Action History handoff result.

### Supplemental application launcher observation

On Xiaomi 2201116SC / Android 13 (API 33), the owner requested **Open browser**, selected Chrome, and proceeded through the one-time approval flow. Chrome was brought to the foreground and displayed its Google start page. Owner-provided screenshots show Chrome in the foreground at 1:07 AM and again at 1:24 AM on December 12, 2026.

- Foreground handoff to Chrome after the approval flow: observed.
- The latest screenshot still does not show the selected Android component or the corresponding Avenelle Action History `Approved · Completed` / `handoff` entry.
- Keep APP-01 Pending until the exact selected target and Action History outcome are also checked. This observation is not evidence that the browser completed any subsequent website operation.

### Supplemental reminder cancellation observation

On the same Xiaomi 2201116SC / Android 13 (API 33) device and PR #10 build, the owner then used the reminder cancel control for the reminder after its row showed `Notification posted`. The Actions list subsequently showed the reminder as `Cancelled`.

- App-side cancellation state: observed.
- Source implementation calls both `AlarmManager.cancel` and `NotificationManager.cancel`.
- The notification shade was not captured again after cancellation, so visual removal of the already-posted notification was not independently observed.
- This single-item cancellation does not complete REM-03, which still requires the two-reminder edit/cancel sequence and observation of the original and edited delivery windows.
- Device time was shown as 1:03–1:04 AM in screenshots; the app displayed the timezone label `IST`. The device timezone configuration was not independently inspected.

Record this as a supplemental cancellation observation, not as a pass for REM-03.

## Integrated main build smoke test

**Device:** Xiaomi 2201116SC, Android 13 (API 33).  
**Build:** integrated `main` commit `8f319dcb35656540a3ea86ccd14b60466d40aa6b`; APK SHA-256 `39bdb7400bade0a3aa1602458235c4b7abcce9e72c32736b06b1b5e9810eb8b2`.

- The owner removed the previous app installation, installed the integrated build, and signed in with the existing account.
- Termux PostgreSQL 18.2 remained the development database; the API ran in the Ubuntu 24.04 Proot environment. The owner verified `/health/live` returned `{"status":"alive"}` and `/health/ready` returned `{"status":"ready"}`.
- The conversation drawer showed two existing conversations. The owner opened both and confirmed their earlier Arabic messages and mock-provider replies were present.
- In one restored conversation, the owner sent `اختبار النسخة المدمجة من Avenelle - 12 ديسمبر` and received a mock-provider reply.
- The owner closed Avenelle from Android's recent-apps view, relaunched it, reopened the same conversation, and confirmed the new user message and assistant reply remained visible.
- **Result: Pass — account-backed conversation history survived app removal/reinstallation, and the new conversation turn survived an app process restart.** The final result was owner-confirmed in chat; no separate post-relaunch screenshot or sanitized device log was supplied.
- The avatar portrait was visible in the integrated chat screen. This confirms the widget/artwork is present, not that its animation timing, reduced-motion behavior, or performance has passed physical measurement.
- Removing the previous app installation also removed its local Android Keystore key and device-local note/reminder data. Those device-local records are not expected to return through account sign-in. This does not indicate loss of PostgreSQL-backed conversation history.

## Automated evidence and integration gate

Exact-head CI covers 66 PostgreSQL tests, 48 Flutter tests, Kotlin JVM destination tests, and the Android debug build. Flutter uses synthetic Android ports for approval, account, reminder, and uncertain-execution checks. These results provide separate evidence from the hardware record.

The avatar and Android Action Engine are integrated on `main` at `8f319dcb35656540a3ea86ccd14b60466d40aa6b`; exact-main CI passed the API, Android, and secrets jobs. The integrated build has passed the owner-reported conversation restoration and process-restart smoke test recorded above. Re-run remaining APP/REM/URL cases against this integrated artifact before treating the complete Action Engine suite as validated on `main`. Test avatar microphone readiness, local TTS, reduced motion, backgrounding, and interrupted playback. TalkBack remains deferred until the owner schedules it. Production registration remains disabled pending email ownership verification and account recovery; production deployment and public release require separate approval.
