# Physical-device test report

**Status: NOT EXECUTED. No physical Android device was available.** Nothing in
this file is a pass. Results marked "emulator" were produced on the Pixel 8 Pro
AVD (Android API 37, x86_64) and are **not** physical-device results.

Fill in the *Result* column on a real phone using a **release-signed or
profile build**, with fictional data only. Record device model, Android
version, build number and date at the top before you start.

| Field | Value |
|---|---|
| Device model / Android version | _to fill_ |
| Build (version, signing) | _to fill_ |
| Tester / date | _to fill_ |

## A. Already run on the emulator (for reference only)

| Test | Result | Where |
|---|---|---|
| Debug APK builds and installs | Pass (emulator) | `flutter build apk --debug` |
| First-run flow: onboarding, profile, account, expense, reports, backup screen | Pass (emulator) | `integration_test/app_flow_test.dart` (one earlier run failed once at a button lookup, then passed twice) |
| Notification: immediate, scheduled (inexact) delivery, reschedule, cancel | Pass (emulator) | `integration_test/notification_delivery_test.dart` |
| Database encryption: engine in APK, plaintext migrates, encrypted file reopens | Pass (emulator) | `integration_test/database_encryption_test.dart` |
| Receipts: legacy plaintext file converted, new file encrypted, wrong key refused, image displays | Pass (emulator) | `integration_test/receipt_encryption_test.dart` |
| `FLAG_SECURE` hides the app in recents | Pass (emulator) | earlier phase |

## B. To run on a physical device

| # | Test | Steps / expectation | Result |
|---|---|---|---|
| 1 | Install and first launch | Install the release APK/AAB; app opens, onboarding shows | |
| 2 | Upgrade install | Install the previous version with data, then this one; data intact and the database is encrypted afterwards (file no longer readable as SQLite without the key) | |
| 3 | PIN setup and unlock | Set a PIN, close, reopen, unlock; wrong PIN lockout escalates | |
| 4 | Biometrics | Enable fingerprint/face; unlock works; cancel falls back to PIN; enrolment removed falls back safely | |
| 5 | Forgot PIN | Reset with email + password; wrong password locks out | |
| 6 | Screenshot protection | Screenshot and recent-apps preview are blank; the toggle in Security turns it off | |
| 7 | Add / edit / delete transactions, undo | Balances update; undo restores | |
| 8 | Categories and subcategories | Create, rename, archive, delete-if-unused; roll-up in reports and budgets | |
| 9 | Budgets, goals, recurring, bills, subscriptions, fixed deposits | Create and use each; due dates and alerts behave | |
| 10 | Receipts | Attach from camera and gallery; permission denial handled; deleting the transaction removes the file | |
| 10b | Receipts encrypted | After an upgrade from a build with plaintext receipts, old and new receipts both display; deleting and restoring a backup keeps them | |
| 11 | Backup: encrypted | Save to Files/Drive; restore on a clean install; wrong password refused | |
| 12 | Backup: unencrypted | Warning shown first; restores | |
| 13 | CSV and PDF export | Warning shown first; files open in a spreadsheet / PDF viewer | |
| 14 | Notifications: permission | Grant, deny, later revoke in Settings; app explains | |
| 15 | Notifications: delivery | Bill/budget/goal reminders arrive at the set time (inexact timing acceptable) | |
| 16 | Notifications: reboot | Reboot the phone; scheduled reminders still arrive | |
| 17 | Notifications: time-zone / clock change | Change zone; reminders move to local time | |
| 18 | Notification tap: app closed, backgrounded, locked | Opens the right record after unlocking | |
| 19 | Encryption: key lost | Do not test key loss on real data. Use a throwaway install: clear the app's data in Android Settings and confirm the app starts clean (new key, empty database). | |
| 20 | Encryption: performance feel | With about 20k imported transactions, lists scroll smoothly; cold start under a few seconds | |
| 21 | Dark/light, large font (200%), reduce motion, TalkBack | No clipped text; controls reachable and labelled | |
| 22 | Rotation / split screen | Layout adapts; no crash | |
| 23 | Interrupted restore | Kill the app during a restore; data is the old data, not half-restored | |
| 24 | Low storage | Backup fails with a clear message | |
| 25 | Release build behaviour | Notifications, biometrics and file picker work with the release signing and (if enabled) R8 | |

## C. Result summary

_Not executed. Do not mark the app release-ready until section B is complete._
