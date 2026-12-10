# Android action validation

## Build and install

Use the private GitHub Actions artifact named `avenelle-android-debug-<commit>`. Extract it, compare `COMMIT_SHA` with the PR head and run `sha256sum -c SHA256SUMS`. Install with `adb install -r avenelle-debug.apk`. For a local test API on the host, enable USB debugging and run `adb reverse tcp:8000 tcp:8000`. Sign in with a development account.

## Automated coverage

The PostgreSQL suite covers tenant-bound validation, authentication, schemas, bounded input, migrations and the checked-in OpenAPI document. Flutter tests exercise local notes, approval binding, replay, expiry, account isolation, revocation, reminders and uncertain outcomes with synthetic ports. Kotlin JVM tests cover HTTPS validation. The build compiles the Android receiver, manifest and method channel.

## Physical release checks

- Use Android 13 or newer and one older supported version. Test English, Arabic, TalkBack and a large font size.
- Test installed, removed and disabled launcher targets. Check what the browser or app link resolver does with an explicitly confirmed HTTPS URL.
- Verify notifications allowed, denied and disabled in Settings. Test reboot, process death, force-stop, Doze, cancellation, and an edit near its previous due time. Record scheduled versus posted timestamps.
- Test moving between time zones and selecting a daylight-saving transition. Verify the approval review shows the intended instant.
- Sign in to two accounts on one device. Confirm notes, permissions and history remain separate. Use generic reminder notifications and verify that signing out never exposes private notification content.
- Background the approval, rotate or recreate the activity, and invalidate the current session. Confirm stale approvals cannot execute. Verify that a handoff recorded as uncertain does not repeat.
- Verify encrypted storage and recovery on a physical device. Record build SHA, Android version, launcher, and device-specific scheduling behavior.

These device checks remain a release gate.
