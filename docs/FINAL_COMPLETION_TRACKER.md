# Final completion tracker

Started 2026-12-23. Status values: **Done**, **Partial**, **Blocked** (needs the owner or hardware), **Pending**.

## Phase 1 — Workspace verification: Done
Baseline re-run on the committed tree (`main` = `origin/main` = `d431cfe`): `flutter analyze` clean, **436 tests passed**, hand-written coverage **66.1%** (8242/12471), debug APK builds, no device attached (`adb devices` empty).
Gaps carried over from the previous roadmap: no DB encryption, no subcategories, merchant totals not currency-guarded, pending savings allocations survive deletion of their income, a deleted bill payment left the bill's due date advanced, notification delivery never verified on a device, no release keystore, CI never run on GitHub (no `gh` CLI or network check available here).

## Phase 2 — Database-at-rest encryption: **Blocked on your approval** (design below in the final report)
Spike done in a scratch project (not in the app): `sqlite3` 3.5.2 with `hooks: user_defines: sqlite3: source: sqlite3mc` builds on this machine and gives SQLite3 Multiple Ciphers 2.7.1. A database written with a raw key has a non-SQLite header, opening it without the key fails, and the right key reads it back. **Not yet verified: the Android native build of sqlite3mc** (needs the actual APK build once approved).

## Phase 3 — Categories and subcategories: Done (software-verified)
- Schema v10, additive: `categories.parent_id` (nullable, FK to `categories.id`) + index. Existing ids and rows are untouched; migration tested from v1..v9.
- Two levels maximum; a subcategory must have a top-level parent of the same kind; no cycles possible (a category with children cannot get a parent; a parent cannot be a subcategory); names unique per parent.
- Archive/restore (archiving a parent archives its subcategories; cannot restore a child under an archived parent). Delete only when nothing references the category (transactions, split parts, budgets, templates, recurring rules, bills, subscriptions, savings rules, merchant defaults, subcategories); otherwise archive.
- Categories screen: search, nested list, transaction counts, add subcategory, edit/move, archive, delete.
- Integrated: transaction form (chips and split dropdowns show "Parent › Child"), filters (choosing a parent includes its subcategories), recurring/bill/subscription/budget/merchant pickers, templates (store a category id), budgets (a parent budget counts its subcategories; no double counting), dashboard spending card, reports (parent roll-up + subcategory lines), weekly review, insights, CSV (label column), backup/restore (parent_id round-trips; a v9 backup restores flat).
- Not done: default sample subcategories are **not** seeded (existing users would get unrequested categories); PDF report still lists top-level categories only.
- Tests: `subcategory_test` (16), `categories_flow_test` (4), migration test extended.

## Phase 4 — Financial logic: Done for confirmed defects; one decision left
Fixed and regression-tested (`financial_integrity_test`, 13 tests):
- Deleting a bill/subscription payment's transaction now rolls the due date back (only if that payment produced the current due date); undo restores it.
- Deleting income removes a **pending** savings suggestion based on it (undo restores it). Applied allocations stay by design (money was deliberately earmarked).
- `merchantTotals` accepts a currency and the report passes it (it was already fed single-currency data, now guarded).
- Boundary tests: year-end/leap-February month windows, week spanning New Year, 23:59:59 vs 00:00:00 attribution, 31st-anchored monthly dates through a leap February, leap-day yearly, FD interest over 366 days.
Decision for you: should *applied* savings allocations be reversed when their income is deleted? Current: no. Proposed: keep, but show a note. Not changed.
Duplicate-transaction prevention: the double-tap guard exists (Phase 11); no repository-level duplicate detection was added (two identical real purchases are legitimate).

## Phase 5 — Notification verification: Pending (emulator work in progress, see report)
## Phase 6 — Security hardening review: Pending
## Phase 7 — UI/UX and accessibility sweep: Pending
## Phase 8 — Coverage expansion: Pending (current 66%)
## Phase 9 — Dependencies and performance: Pending
## Phase 10 — Android release preparation: Blocked on keystore + application ID confirmation
## Phase 11 — Physical-device acceptance: Blocked (no device)
## Phase 12 — CI and code quality: Pending (CI never run on GitHub)
## Phase 13 — Final documentation: Pending

## Status update — 2026-12-23 (end of this working session)

| Phase | Status |
|---|---|
| 5 Notifications | Emulator delivery verified (immediate, scheduled, reschedule, cancel; Pixel_8_Pro AVD, API 37). **Emulator only.** Reboot, time-zone change, terminated/locked tap, permission revocation, upgrade and physical device are unexecuted. |
| 6 Security | KDF raised to 310,000 iterations (old backups still open); warnings before unencrypted backup/CSV/PDF; `docs/SECURITY.md` rewrite still to do. |
| 7 UI/UX | 20 screens x 3 conditions sweep passes (small screen at 2x text, dark at 1.5x, landscape). Real screenshots not yet captured. |
| 8 Tests | 490 tests pass (baseline 436). Hand-written coverage 75.3% (9644/12814, `.g.dart` excluded; baseline 66.1%). **Below the 80% target.** Largest remaining gaps: transaction form, filter sheet, automation, tag/merchant detail, notification gateway, app_router. |
| 2 Encryption | Was awaiting approval of the design at this point; approved and implemented later (see below and `docs/SECURITY.md`). The proposal document has since been removed. |
| 9-13 | Dependency/perf on a file-backed DB, Android release prep, device report, CI review and final docs remain; release steps need a keystore, a confirmed application ID and a physical device. |

Checks at this point: `flutter analyze` clean, `flutter test --coverage` 490 passed.

## Phase 2 — database encryption: implemented (2026-12-23)

Approved design implemented as proposed. Files: `lib/core/database/database_encryption.dart`, `database_connection.dart`, `lib/app/database_recovery_app.dart`, `pubspec.yaml` (`hooks.user_defines.sqlite3.source: sqlite3mc`; `sqlite3` moved to dependencies).

* Unit tests: 17 in `test/unit/database_encryption_test.dart` (migration, crash recovery at each step, wrong/missing key, start fresh, end-to-end through `AppDatabase`). Full suite: 507 tests pass, `flutter analyze` clean, hand-written coverage 75.5%.
* Android: `flutter build apk --debug` succeeds and the APK contains `libsqlite3mc.so`. `integration_test/database_encryption_test.dart` and `app_flow_test.dart` passed on the Pixel 8 Pro emulator (API 37). One earlier `app_flow_test` run failed once at a button lookup and passed on two reruns (emulator warm-up; not reproduced). **Emulator only; not a physical-device result.**
* Not done: receipts are not encrypted (decision); performance of the encrypted database on 50k rows not yet measured (Phase 9); physical-device check of Keystore-backed key storage.
* `docs/SECURITY.md` rewritten (threat model, architecture, key management, backup security, limitations, evidence).

## Final status — 2026-12-23

| Phase | Status |
|---|---|
| 1 Workspace verification | Done |
| 2 Database encryption | Done (software + emulator); device pending |
| 3 Subcategories | Done |
| 4 Financial integrity | Done (open decision: reverse *applied* allocations when income is deleted; today they stay) |
| 5 Notifications | Emulator verified; reboot, time-zone, tap states, revocation, upgrade and physical device are **manual/pending** (see DEVICE_TEST_REPORT.md) |
| 6 Security hardening | Done: KDF 310k, plaintext warnings, SECURITY.md rewritten |
| 7 UI/UX and accessibility | 20-screen sweep passes; found and fixed overflows incl. filter sheet date row. **Real screenshots not captured** (needs a run on a device with fictional data) |
| 8 Tests | **523 tests, 80.2% hand-written coverage** (82.0% excluding Drift table definitions). Target met |
| 9 Dependencies and performance | File-backed plain vs encrypted scale test done (TEST_REPORT.md). `flutter pub outdated`: patch/minor updates available (drift 2.36, go_router 18.2, local_auth 3.0.4, pdf 3.14, file_picker 13.6, fl_chart 1.3.2); `sqlite3` 3.9.3 and `flutter_local_notifications` 23.x are newer but deliberately not taken (sqlite3mc hook just validated; 23.x needs Android SDK 37 resolution). No upgrades made, to keep the validated set stable; run a separate upgrade pass with the suite |
| 10 Android release prep | Debug build verified; native sqlite3mc in APK. **Blocked on owner:** release keystore + `key.properties`, application ID confirmation, SDK licences; merged release manifest and R8 review need a release build. Release builds are refused without a keystore. No keys created |
| 11 Physical-device testing | **Not executed**; checklist in DEVICE_TEST_REPORT.md |
| 12 CI | Workflow reviewed; never observed running on GitHub (no `gh` here). It still installs `libsqlite3-dev`, which the sqlite3mc hook no longer needs; harmless, unverified on Linux CI |
| 13 Documentation | README, CHANGELOG, STATUS, ARCHITECTURE, SECURITY, RELEASE, RELEASE_CANDIDATE, TEST_REPORT, DEVICE_TEST_REPORT, USER_GUIDE, PRIVACY_POLICY_DRAFT, RELEASE_NOTES updated/created |

**Classification: Release candidate — external blockers pending.**

## Receipt encryption — 2026-12-24

Receipt images are now encrypted at rest (AES-256-GCM, `EXRC1` + nonce + ciphertext + tag; key = HKDF-SHA256 of the database key). Legacy plaintext receipts are read transparently and converted in place at start-up. The picker's plaintext cache copy is deleted on phones. 533 tests pass, 80.5% coverage. **Not verified on the emulator or a physical device** (added to DEVICE_TEST_REPORT.md as 10b).

Receipt encryption verified on the Pixel 8 Pro emulator (API 37) with `integration_test/receipt_encryption_test.dart`; `app_flow_test` and `database_encryption_test` re-run and pass. Emulator only; a physical device is still pending (checklist item 10b).
