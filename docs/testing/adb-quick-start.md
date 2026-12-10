# ADB Quick Start — Avenelle PR #10

This quick start prepares a **disposable Android test device** for the PR #10 Action Engine validation. It does not merge PRs, change production, or require clearing data on a personal handset.

## Safety first

- Prefer a spare/disposable Android device.
- Use synthetic development accounts A and B and synthetic notes/reminders only.
- Never connect this APK to a production database or production API.
- Do not run `adb uninstall`, `pm clear`, factory reset, or app-data cleanup on your primary phone.
- PR #9 and PR #10 APKs use the same application ID but different debug signing certificates. Android will reject an in-place update between them. If Avenelle is already installed, stop and use a separate test device rather than uninstalling it from a device containing data you need.
- The APK is a PR #10-only build. It does not include the PR #9 avatar changes.
- Physical tests remain Pending until actually executed and recorded.

## 1. Download and verify the APK

Open the [private PR #10 GitHub Actions artifact](https://github.com/MohammedEmad333/Avenelle/actions/runs/48552186569/artifacts/16409047087) while signed into an account with repository access. Download the ZIP and extract it to a new folder.

The archive should contain:
- `avenelle-debug.apk`
- `COMMIT_SHA`
- `SHA256SUMS`

Expected build commit:

```text
888e7750b9b52e89a88d522d1a085671844a9993
```

Expected APK SHA-256:

```text
6373cae703229c034aca82c40e9d42fe43fcb8d01e13005b8b7b9e0a999c4f33
```

### Windows PowerShell

Replace the ZIP path with the file you downloaded:

```powershell
$ArtifactZip = "$HOME\Downloads\avenelle-pr10-artifact.zip"
$ExtractDir = "$HOME\Desktop\avenelle-pr10-test"
New-Item -ItemType Directory -Force -Path $ExtractDir | Out-Null
Expand-Archive -LiteralPath $ArtifactZip -DestinationPath $ExtractDir
Set-Location $ExtractDir

Get-Content .\COMMIT_SHA
Get-Content .\SHA256SUMS
$Actual = (Get-FileHash .\avenelle-debug.apk -Algorithm SHA256).Hash.ToLower()
$Expected = "6373cae703229c034aca82c40e9d42fe43fcb8d01e13005b8b7b9e0a999c4f33"
if ($Actual -ne $Expected) { throw "APK checksum mismatch. Do not install this file." }
"APK checksum verified: $Actual"
```

Confirm that `COMMIT_SHA` contains the expected commit above. Do not install if the checksum or commit does not match.

### macOS / Linux

```sh
unzip avenelle-pr10-artifact.zip -d avenelle-pr10-test
cd avenelle-pr10-test
cat COMMIT_SHA
sha256sum -c SHA256SUMS
```

The expected APK hash is printed above. If `sha256sum` is unavailable on macOS, use `shasum -a 256 avenelle-debug.apk` and compare the result manually.

## 2. Prepare the Android test device

On the disposable test phone:

1. Enable Developer Options.
2. Enable USB debugging.
3. Connect the phone to the computer using a data-capable USB cable.
4. Unlock the phone.
5. Accept the USB debugging authorization prompt. Do not enable "Always allow" on a shared computer.

Install Android SDK Platform Tools on the computer and confirm that `adb` is available.

### Windows PowerShell

```powershell
adb version
adb devices -l
```

### macOS / Linux

```sh
adb version
adb devices -l
```

The device must appear with state `device`, not `unauthorized` or `offline`.

If more than one device is listed, copy the intended serial into the variable below and use `-s $Serial` for every command. Keep the serial private when sharing logs.

### Windows PowerShell

```powershell
$Serial = "PASTE_THE_TEST_DEVICE_SERIAL"
adb -s $Serial get-state
adb -s $Serial shell getprop ro.product.model
adb -s $Serial shell getprop ro.build.version.release
adb -s $Serial shell getprop ro.build.version.sdk
```

### macOS / Linux

```sh
SERIAL="PASTE_THE_TEST_DEVICE_SERIAL"
adb -s "$SERIAL" get-state
adb -s "$SERIAL" shell getprop ro.product.model
adb -s "$SERIAL" shell getprop ro.build.version.release
adb -s "$SERIAL" shell getprop ro.build.version.sdk
```

## 3. Check for an existing Avenelle installation

Before installing, inspect the package:

```sh
adb -s SERIAL shell pm path com.mohammedemad333.avenelle
```

Replace `SERIAL` with the selected device serial.

- If the command prints a package path, Avenelle is already installed. **Do not uninstall it or clear its data on your primary phone.** Use a separate disposable device for this PR #10 APK because PR #9 and PR #10 have different debug signers.
- If no package path is returned on the disposable test device, continue.
- Do not use `adb install -r` to work around a signature mismatch.

## 4. Start the development backend

The app needs the independent Avenelle development API for account sign-in and server-backed actions. Run it on the computer, not on a production server.

Prerequisites:
- Python 3.12.
- PostgreSQL 17.
- A dedicated disposable Avenelle development database and restricted development role.
- The repository checkout at the PR #10 tested commit or a compatible reviewed development checkout.

Follow the backend section in the [repository README](https://github.com/MohammedEmad333/Avenelle/blob/feat/android-action-engine/README.md#backend). Configure `AVENELLE_DATABASE_URL` with your local development database credentials. Never paste the URL, password, session token, or generated secret into chat or commit them to Git.

The essential environment is:

```text
AVENELLE_ENV=development
AVENELLE_DATABASE_URL=<your dedicated development PostgreSQL URL>
AVENELLE_RATE_LIMIT_SECRET=<a newly generated random secret>
```

From `services/api`, install the pinned requirements, apply migrations, and start Uvicorn using the README instructions. Keep the service bound to localhost unless your local environment requires otherwise.

Before connecting the phone, verify from the computer that:

```text
http://127.0.0.1:8000/health/ready
```

returns HTTP 200. A 503 means the database or expected migration is not ready; stop and fix the development environment rather than using a different database.

## 5. Install and connect the phone

Only continue if:
- APK commit and checksum were verified.
- The selected device is the disposable test phone.
- No existing Avenelle installation with data you need is present.
- The development API readiness endpoint returns HTTP 200.

Install:

```sh
adb -s SERIAL install avenelle-debug.apk
adb -s SERIAL reverse tcp:8000 tcp:8000
adb -s SERIAL reverse --list
adb -s SERIAL shell am start -n com.mohammedemad333.avenelle/.MainActivity
```

Replace `SERIAL` with the device serial. The reverse mapping makes the phone's `127.0.0.1:8000` reach the development API on the connected computer.

Sign in with synthetic development account A. Create a second synthetic account B for isolation tests. Do not use your normal account, real email, personal notes, or private reminders.

## 6. Run tests in a safe order

Use the detailed [30-case Action Engine validation guide](android-action-validation.md). Recommended order:

1. Confirm app startup, API connection, and sign-in.
2. Test APP-01 and APP-04 before testing stale/missing app cases.
3. Test NOTE-01 and NOTE-02 with synthetic markers. Verify account isolation with NOTE-03.
4. Test URL-01 through URL-03 using only benign destinations such as `https://example.org/check?case=1`.
5. Test AUTH-01 through AUTH-07. Do not attempt to bypass or weaken the app's authorization checks.
6. Test REM-01 through REM-08, recording the requested instant, actual notification time, timezone, Android version, and battery state.
7. Test TalkBack and Arabic RTL cases A11Y-01 through A11Y-03.

Reminder delivery uses Android inexact alarms. A reminder may be delayed by Doze, battery saver, OEM policy, or force-stop. Record actual behavior; do not interpret registration as proof of delivery or treat the requested time as an exact guarantee.

For offline note checks, sign in first, then remove the development API reverse mapping and disable Wi-Fi/mobile data. Restore networking and the reverse mapping before any sign-in that requires the API.

## 7. Capture sanitized diagnostics

Start a process-scoped log capture only when investigating a failure. Do not collect broad device logs unnecessarily.

### Windows PowerShell

```powershell
$Package = "com.mohammedemad333.avenelle"
$Pid = (adb -s $Serial shell pidof -s $Package).Trim()
if (-not $Pid) { throw "Avenelle is not running." }
adb -s $Serial logcat -T 1 --pid=$Pid -v threadtime |
  Tee-Object .\avenelle-device-local.log
```

Press Ctrl+C to stop.

### macOS / Linux

```sh
PACKAGE="com.mohammedemad333.avenelle"
APP_PID="$(adb -s "$SERIAL" shell pidof -s "$PACKAGE" | tr -d '\r')"
test -n "$APP_PID" || { echo "Avenelle is not running"; exit 1; }
adb -s "$SERIAL" logcat -T 1 --pid="$APP_PID" -v threadtime > avenelle-device-local.log
```

Stop with Ctrl+C.

Before sharing any log, remove:
- Device serials and unique device identifiers.
- Account IDs, email addresses, and tokens.
- Note content and reminder titles.
- URL query strings that may contain private data.
- Unrelated notifications and application output.

Keep raw logs local. Share only short sanitized excerpts associated with a test ID.

## 8. Record actual results

For each test in `android-action-validation.md`, record:
- Test ID.
- Device model and Android version/API level.
- APK commit SHA.
- Steps actually executed.
- Expected behavior.
- Actual behavior.
- Local date/time and timezone.
- Pass, Fail, Blocked, or Pending.
- Sanitized evidence reference.

Use:
- **Pass:** Observed behavior matches the expected result.
- **Fail:** A reproducible discrepancy occurred.
- **Blocked:** A prerequisite or timing window was unavailable.
- **Pending:** The test has not been run.

Do not mark any test as passed based only on CI, source inspection, or APK compilation.

## 9. Stop conditions

Stop and report rather than improvising if:
- The APK checksum or embedded commit differs.
- The device is not the intended disposable test device.
- A signature mismatch appears.
- The backend readiness check fails.
- The app unexpectedly targets a production service.
- An action targets real data or an unintended application.
- A reminder or approval behaves ambiguously.
- A test would require deleting data from a primary phone.

No production deployment, public release, PR merge, or NOVA-AI modification is part of this test procedure.
