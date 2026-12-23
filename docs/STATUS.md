# Expenso V2 — Implementation status

An honest account of what is built, what is partial, and what is not built.
Version 2.0.0+1.

## Verification performed

| Check | Result |
|---|---|
| `flutter analyze` | clean |
| Unit, database, widget, accessibility tests | pass (`flutter test`) |
| Service-level end-to-end journey (`test/integration/full_journey_test.dart`) | pass |
| UI integration test on Android emulator (`integration_test/app_flow_test.dart`) | pass |
| Schema migration v1→v10 (`test/unit/migration_test.dart`) | pass |
| Performance with 20,000 transactions (`test/unit/performance_test.dart`) | queries ≤ ~18 ms except year bucketing (~270 ms) and full export fetch (~410 ms); indexes verified with `EXPLAIN QUERY PLAN` |
| Memory-leak tracking in widget tests | enabled; real leaks fixed; `TextPainter` (fl_chart) and Flutter image-cache handles ignored by class name |
| Android debug APK build | succeeds; release build refused until a keystore exists (not built) |
| Manifest permissions | source manifest: biometric, notifications, boot-completed; debug build adds INTERNET/vibrate; merged release manifest not inspected |
| iOS, macOS, Windows, Linux builds | **not built or run** (needs a Mac; Windows Developer Mode is off on the build machine) |
| Web | not supported (SQLite/file/secure-storage plugins) |

## Feature matrix

**Done**: read-only activity history (search, type and date filters, details, links to records), tag manager (colour, rename, merge, archive, delete, usage, any/all multi-tag filter), merchant directory (list, add, edit, archive, delete-if-unused, search, history, spend, filter), profile + onboarding, accounts (ledger-derived balances, no cached balance), categories, income/expense/transfer (incl. cross-currency), split transactions, tags, receipts (mobile/desktop), quick entry templates, search/filter, budgets (thresholds), savings goals + rules + allocations, subscriptions, bills, recurring rules (idempotent), fixed deposits, forecast, net worth, reports/charts, health score, CSV/PDF export, AES-GCM encrypted backup and restore, PIN + biometric lock, in-app notification centre, local notifications, light/dark themes, glass/clay design system, adaptive layouts, reduce-motion, accessibility (contrast, tap targets, text scaling), finance settings, about page.

**Partial**
- *Notifications on a device*: tap routing, cold start, time-zone refresh and permission checks are covered by unit/widget tests only; delivery has not been verified on a device or emulator.
- *Receipts* are not available on web (web unsupported anyway).
- *Desktop layouts* adapt (rail/sidebar, readable width) but panels are not resizable and there is no master-detail pane.
- *flutter_local_notifications* is pinned to 22.3.3 because 23.x requires an Android SDK platform the toolchain here does not expose.

**Not built**
- Password login on every launch or a "remember me" session. The profile email and password are used only to reset a forgotten PIN; app unlock is PIN/biometric.
- Encryption of receipt images (the database file itself is encrypted at rest).
- Cloud sync, bank connections, multi-user (out of scope by design).

## Release notes
- Release signing uses `android/key.properties` (git-ignored); without it release builds are refused (no debug-key signing) — see `RELEASE.md`.
- The AGP `lintVital` task crashes inside third-party plugin modules, so it is disabled for them in `android/build.gradle.kts`.

## Notifications (Phase 6)

- Tapping a notification opens the specific bill, subscription, deposit, goal, budget or screen. Payloads are validated against a whitelist of in-app routes.
- A tap while the app is locked, or one that launched the app, is held and delivered after unlock.
- A deleted destination opens the notification centre with a "That item no longer exists" message.
- Reminders are rebuilt (debounced) when bills, subscriptions, deposits, goals, budgets, recurring rules or transactions change.
- The device time zone is re-read on every sync; revoked OS permission is detected and shown in settings.
- `flutter_local_notifications` stays pinned at 22.3.3 (23.x needs compileSdk 37 / AGP 9.1).
- Limitations: a time-zone change while the app is closed applies at next launch; reboot rescheduling relies on the plugin's boot receiver (unverified on a device).

## Settings (Phase 8)

- **Date format** (More → Appearance): device default, day first (23 Dec 2026), month first (Dec 23, 2026) or ISO (2026-12-23). Applies app-wide at once; CSV and backups stay in fixed formats.
- **Reduce transparency** now gives opaque cards with a clearly visible outline (contrast-tested) and no blur.

## Data integrity and performance (Phase 10)

- Reports and Financial health no longer load every transaction: net worth and trends come from database aggregates (about 40x faster at 50,000 transactions, verified equal to the previous results).
- **Data health** (Backup & restore): checks the database and offers safe repairs for a few well-understood inconsistencies. Counts only; repairs are confirmed and audited.
- Scale tests cover 1,000 to 50,000 transactions. Timings are from a desktop test run, not a phone.

## Testing (Phase 11)
523 tests pass; hand-written-code line coverage 80.2% (generated files excluded; 82.0% also excluding Drift table-definition files). See TEST_REPORT.md. Device and Windows integration tests have not been run (no device here; Windows needs Developer Mode). See COMPLETION_AUDIT.md.

## Android release prep (Phase 12)
Debug APK builds; app flow integration test passes on an Android emulator; FLAG_SECURE verified on the emulator. Release builds are refused until `android/key.properties` exists (no debug-key signing). Physical-device and release-build testing not done. See RELEASE.md and COMPLETION_AUDIT.md.

## CI and code quality (Phase 13)
Stricter lints enabled and clean; CI gains coverage, secret-file guard and a debug APK build job (not yet run on GitHub). Dependencies not upgraded (minor updates pending, see COMPLETION_AUDIT.md).
