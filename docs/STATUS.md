# Expenso V2 — Implementation status

An honest account of what is built, what is partial, and what is not built.
Version 2.0.0+1.

## Verification performed

| Check | Result |
|---|---|
| `flutter analyze` | clean (re-run before each commit) |
| Unit, database, widget, accessibility tests | pass (`flutter test`) |
| Service-level end-to-end journey (`test/integration/full_journey_test.dart`) | pass |
| UI integration test on Android emulator (`integration_test/app_flow_test.dart`) | pass |
| Schema migration v1→v6 (`test/unit/migration_test.dart`) | pass |
| Performance with 20,000 transactions (`test/unit/performance_test.dart`) | queries ≤ ~18 ms except year bucketing (~270 ms) and full export fetch (~410 ms); indexes verified with `EXPLAIN QUERY PLAN` |
| Memory-leak tracking in widget tests | enabled; real leaks fixed; `TextPainter` (fl_chart) and Flutter image-cache handles ignored by class name |
| Android debug and release APK builds | succeed |
| Release manifest permissions | biometric, notifications, boot-completed, vibrate only — **no INTERNET** |
| iOS, macOS, Windows, Linux builds | **not built or run** (needs a Mac; Windows Developer Mode is off on the build machine) |
| Web | not supported (SQLite/file/secure-storage plugins) |

## Feature matrix

**Done**: profile + onboarding, accounts (ledger-derived balances, no cached balance), categories, income/expense/transfer (incl. cross-currency), split transactions, tags, receipts (mobile/desktop), quick entry templates, search/filter, budgets (thresholds), savings goals + rules + allocations, subscriptions, bills, recurring rules (idempotent), fixed deposits, forecast, net worth, reports/charts, health score, CSV/PDF export, AES-GCM encrypted backup and restore, PIN + biometric lock, in-app notification centre, local notifications, light/dark themes, glass/clay design system, adaptive layouts, reduce-motion, accessibility (contrast, tap targets, text scaling), finance settings, about page.

**Partial**
- *Reduce transparency* only swaps glass for solid surfaces.
- *Notification tap* opens the current weekly review rather than the specific item.
- *Receipts* are not available on web (web unsupported anyway).
- *Desktop layouts* adapt (rail/sidebar, readable width) but panels are not resizable and there is no master-detail pane.
- *flutter_local_notifications* is pinned to 22.3.3 because 23.x requires an Android SDK platform the toolchain here does not expose.

**Not built**
- Password sign-in on every launch. Email + password sign-in is shown after the profile is created and after logging out; later launches use the PIN/biometric lock if one is activated. Credentials are verified locally only (salted hash), with no server.
- Merchant list screen and tag manager screen.
- Audit-log viewer (logs are recorded in the database).
- Date-format preference (device regional format is used).
- Shared error-state widget (errors are handled per screen).
- Encryption of the database at rest (use device encryption; backups can be encrypted).
- Cloud sync, bank connections, multi-user (out of scope by design).

## Release notes
- Release signing uses `android/key.properties` (git-ignored); without it the build falls back to the debug key — see `RELEASE.md`.
- The AGP `lintVital` task crashes inside third-party plugin modules, so it is disabled for them in `android/build.gradle.kts`.
