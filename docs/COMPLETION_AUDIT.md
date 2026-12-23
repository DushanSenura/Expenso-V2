# Expenso V2 — Completion audit (Phase 1)

Audit date: 2026-12-23. Version audited: `2.0.0+1`, branch `main`, working tree clean
(HEAD `ecd412b`). Read-only audit: no source files were modified.

Status labels: **Verified** (code read and covered by a passing test), **Unverified**
(implemented, no direct test or not runnable here), **Partial**, **Missing**, **Broken**,
**Blocked** (external requirement), **Out of scope**.

## 1. Baseline checks (actually executed)

| Check | Result |
|---|---|
| `flutter --version` | Flutter 3.44.1 stable, Dart 3.12.1 (matches CI pin) |
| `flutter doctor -v` | Android toolchain: **SDK licences status unknown** (`flutter doctor --android-licenses` not run). Windows desktop, Chrome, Edge OK. No Android device/emulator was attached at audit time; no Mac/Xcode. |
| `flutter pub get` | OK. 74 packages have newer, constraint-incompatible versions (not upgraded) |
| `flutter analyze` | **No issues found** |
| `dart format --set-exit-if-changed lib test integration_test` | 188 files, 0 changed — passes |
| `flutter test` | **184 passed, 1 failed** (see D-1). Run twice (full suite and the file alone); failure is deterministic today |
| Integration test on device (`integration_test/app_flow_test.dart`) | **Not run** (no device attached). Contains a single `testWidgets` |
| Release/debug APK build | **Not run** in this audit. STATUS.md claims success; unverified by me |

## 2. Defects and gaps found

| ID | Sev | Finding | Evidence / files | Proposed fix |
|---|---|---|---|---|
| D-1 | High | `full_journey_test` fails: net-worth assets expected 2,171,500, actual 2,211,500 (off by exactly 40,000 = the "Rent" recurring expense). STATUS.md reports this test as passing, so it is either date-dependent (today is 2026-12-23, year-end) or regressed. Root cause **not yet determined**. | `test/integration/full_journey_test.dart:292`; `lib/features/analytics/domain/net_worth.dart`; `lib/features/recurring_transactions/data/recurring_service.dart` | Phase 2: reproduce with fixed clocks, find whether the app or the test is wrong. Must not be "fixed" by loosening the assertion |
| D-2 | High | Notification tap handling is incomplete. Planner already emits item routes (`/bills/:id`, `/goals/:id`, `/budgets/:id`, `/subscriptions/:id`, `/fixed-deposits/:id`, `/recurring`, `/reports/weekly`) and `app.dart` pushes them, so the STATUS.md claim ("opens weekly review") appears stale for the warm-app case — **needs on-device confirmation**. Real gaps: (a) taps while locked are **dropped**, not replayed after unlock; (b) no `getNotificationAppLaunchDetails` → **cold-start taps lost**; (c) no background response handler; (d) no handling of deleted/missing destination record (not verified); (e) read/unread update on tap not verified. | `lib/app/app.dart:30-33`, `lib/features/notifications/data/notification_gateway.dart:167`, `notification_planner.dart` | Phase 6: pending-route store consumed after unlock, launch-details check, destination existence guard, tests |
| D-3 | Medium | Merchant is a free-text nullable column on `transactions`, `transaction_templates`, `recurring_rules`; no merchant table, directory, or screen. | `tables/core_tables.dart:75`, `finance_tables.dart:78`, `obligation_tables.dart:95` | Phase 3: derive directory from text first (no destructive migration), consider a `merchants` table with additive migration v7 |
| D-4 | Medium | Tags are only `id` + unique `name`: no colour, no archive, no merge, no manager screen. `transaction_tags.tag_id` has no `onDelete`, so deleting a tag in use would violate the FK (or be blocked). | `tables/finance_tables.dart:17-32` | Phase 4: additive migration (colour, archived), merge in one DB transaction |
| D-5 | Medium | Audit log is written (≈32 call sites) but there is no viewer. Coverage of required event types (backup/restore, security/settings changes) not yet verified. | `lib/core/database/audit.dart` | Phase 5 |
| D-6 | Medium | No date-format preference; device regional format only. | STATUS.md, settings feature | Phase 8 |
| D-7 | Medium | Reduce-transparency only swaps glass for solid surfaces; readability/contrast of those surfaces not separately verified. | STATUS.md; `lib/design_system/glass` | Phase 8/9 |
| D-8 | Medium | No shared error-state / retry widget; errors handled per screen. | STATUS.md | Phase 9 |
| D-9 | Medium | Desktop: no resizable panels or master-detail. Only relevant if desktop is in release scope (decision needed). | STATUS.md | Phase 9, scope-gated |
| D-10 | Low | Android release falls back to the **debug key** when `android/key.properties` is absent (it is absent). Builds succeed but are not distributable. | `android/app/build.gradle.kts:62-66` | Phase 12: make release builds fail (or clearly warn) without a key; user must supply keystore |
| D-11 | Low | `lintVital` is disabled for all subprojects. Root cause (Kotlin analysis-API mismatch in plugin modules) not investigated; it also disables the check for any module. | `android/build.gradle.kts` | Phase 12: reproduce, try updated AGP/plugins, narrow the exclusion |
| D-12 | Low | Template left in `build.gradle.kts` (`TODO: Specify your own unique Application ID`) though ID is set to `com.novacoretechs.expenso_v2`. `versionCode`/`versionName` come from pubspec (`2.0.0+1`). | `android/app/build.gradle.kts` | Phase 12 cleanup; confirm the application ID is final (cannot change after store publication) |
| D-13 | Low | CI runs only format, analyze, test. No build verification, no `pub outdated`/audit, no integration test. Remote CI result not verified. | `.github/workflows/ci.yml` | Phase 13 |
| D-14 | Low | `expenso_v2.iml` is in the repo root (`*.iml` is git-ignored; check whether tracked). `web/` platform folder exists although web is unsupported. | repo root | Phase 13, verify references before removing |
| D-15 | Info | Test coverage gaps vs. the brief: only 1 UI integration test; no tests for merchant/tag management, notification routing/cold-start, audit viewer, date format, 50k-row dataset. | `test/`, `integration_test/` | Phase 11 |

## 3. Security risks

| ID | Sev | Risk | Notes |
|---|---|---|---|
| S-1 | **High** | **Database is not encrypted at rest.** The PIN only gates the UI; the SQLite file and receipts are plaintext if the device is unencrypted/rooted. | Proposal required before any change (Phase 7). Candidates: SQLCipher via `sqlcipher_flutter_libs` + Drift; random 256-bit key held in `flutter_secure_storage`, never derived from the PIN. Needs migration, backup-format and platform (Android/iOS/desktop) assessment, and an explicit data-loss rollback plan |
| S-2 | Medium | 6-digit PIN with PBKDF2 at 10,000 iterations is weak by current guidance, though lockout and secure storage mitigate it. | Raise iterations with versioned hash upgrade-on-login |
| S-3 | Medium | No screenshot/recents-thumbnail protection (`FLAG_SECURE` absent from manifest and code). Balances visible in app switcher unless privacy mode is on. | Sensitive-screen protection is in Phase 7 scope |
| S-4 | Low | Backups: design reviewed on paper (AES-256-GCM, PBKDF2 120k, tamper detection, transactional restore). Test file `backup_test.dart` exists; I have not yet executed failure-injection scenarios (power loss mid-restore, truncated file). | Phase 7/10 |
| S-5 | Info | Positives verified in manifest: no INTERNET permission declared, `allowBackup="false"`, permissions limited to biometric, notifications, boot-completed. No secrets found in the sources by pattern search (`TODO`/`print`/`mock`: only a `print` in `performance_test.dart`). | |

## 4. Feature classification

Classification below is from reading the code and the test inventory plus the test run. "Verified" means a passing automated test exercises it; nothing was checked on a device.

### Financial management
| Feature | Status | Note |
|---|---|---|
| Accounts, ledger-derived balances | Verified | `ledger_test`, `database_test` |
| Income / expense | Verified | journey test (but see D-1) |
| Transfers, cross-currency | Verified | `ledger_test`, journey test |
| Edit / delete transactions | Unverified | balance consistency after edit/delete needs explicit tests (balances are derived, which structurally helps) |
| Split transactions | Verified | journey test |
| Categories / subcategories | Unverified | no dedicated category test file |
| Tags | Partial | assignable and filterable (single); no manager (D-4) |
| Templates | Verified | `templates_test` |
| Receipts | Unverified | file store tested indirectly; mobile/desktop only |
| Search / filter / sort | Unverified | performance test only; filter correctness untested |
| Merchants | Partial | free text only (D-3) |

### Planning
Budgets and thresholds, savings goals/rules/allocations, bills, subscriptions, recurring (idempotent), fixed deposits, forecast, net worth: **Verified** by `planning_*`, `obligations_*`, `analytics_logic`, journey tests, except net worth/recurring interaction which is the **Broken** journey assertion (D-1). Financial calendar: **Verified** (`calendar_test`).

### Analytics & reporting
Dashboard summaries, analytics, health score, insights, weekly review: **Verified** (`dashboard_*`, `analytics_logic`, `insight_screens`). CSV/PDF export: **Verified** at unit level (`export_test`); PDF visual output not reviewed.

### Application management
| Feature | Status |
|---|---|
| Profile, onboarding | Verified (widget + integration tests) |
| PIN set / verify / lockout | Verified (`pin_service_test`, `pin_setup_flow_test`) |
| Biometric unlock | Unverified (needs real device) |
| Forgotten PIN recovery | Verified at service level (`credential_service_test`) |
| Notification centre / local notifications | Verified at planner level; **Partial** for tap routing (D-2); reboot, time-zone change, permission denial **Unverified** |
| Backup / restore | Verified (`backup_test`, journey) |
| Settings, accessibility | Partial (D-6, D-7); contrast/tap-target tests pass |
| Audit viewer | Missing (D-5) |
| Merchant manager, tag manager | Missing (D-3, D-4) |
| Date format | Missing (D-6) |

### Platforms
| Platform | Status |
|---|---|
| Android | Debug/release APK build **claimed, not re-verified**; licences unknown; no emulator attached |
| Windows | Toolchain present (VS Build Tools, SDK); **not built/tested**; STATUS notes Developer Mode off |
| iOS / macOS | **Blocked** (no Mac) |
| Linux | **Not built** (no Linux host here) |
| Web | Out of scope |

## 5. Release blockers

1. D-1 failing test (must understand before any release).
2. No release keystore (`android/key.properties` missing) — **needs your action**.
3. Database not encrypted at rest (S-1) — decision/approval needed.
4. Notification cold-start/locked tap handling (D-2).
5. No on-device integration test run; Android licences unaccepted on this machine.
6. Remote CI result unknown.

## 6. Decisions I need from you

- Release scope: Android only, or also Windows desktop?
- Database encryption: do you want a proposal (Phase 7) or accept the documented limitation?
- Is `com.novacoretechs.expenso_v2` the final application ID?

---

# Phase 2 results (2026-12-23)

| ID | Outcome |
|---|---|
| D-1 | **Fixed.** Root cause was in the app, not just the test: auto-posted recurring items were stamped 12:00 on their due day, so before noon they were future-dated. Account balances counted them but net worth (`occurredAt <= now`) did not. Posting time is now `min(noon, now)`. Regression test added; confirmed to fail without the fix. |
| D-16 (new) | **Fixed.** `obligation_payments.transaction_id` and `recurring_occurrences.transaction_id` are not foreign keys. Deleting the underlying transaction left a bill "paid" with the money returned, and an occurrence "posted" pointing at nothing. Delete now un-pays the bill / returns the occurrence to pending (no silent re-post); undo restores both links. Known consequence: a recurring bill's `nextDue` stays advanced after un-paying. |
| D-17 (new) | **Fixed.** Category rename skipped the duplicate-name check that `add` has; rename and archive were not audited. |
| D-18 (new) | **Not implemented, needs your decision.** Subcategories do not exist (flat `categories` table, no parent). The brief lists them; adding them needs a schema migration (v7). |
| Money precision | Verified by reading: balances, transactions, budgets and goals use integer minor units; `double` appears only in FD interest estimates (documented, rounded), ratios, percentages and the health score. Percent inputs convert to basis points. No amount is parsed through `double`. |
| Edit/delete/restore consistency | Now tested: transfer re-pointing, cross-currency edit/delete, rejected edit leaves original untouched, split to single and back, delete of a missing record. Balances are derived from the ledger, so no cached balance can drift. |

Observations not changed: goal contributions and savings allocations are not tied to ledger transactions, so deleting the income that triggered an allocation leaves the contribution in place (design choice, flagged for Phase 10).

Not verified in Phase 2 (need device or later phases): biometrics, local notification delivery, reboot/time-zone behaviour, receipts on a device, PDF visual output, accessibility on real hardware.

Executed: `dart format` clean (189 files), `flutter analyze` no issues, `flutter test` **196 passed, 0 failed** (was 184/1 failed; 11 tests added, 1 failure fixed).

---

# Phase 3 results — Merchant management (2026-12-23)

**Design.** Transactions keep their existing free-text `merchant` column; it remains the link to the new `merchants` directory (matched case-insensitively). No column was added to `transactions`, nothing is rewritten by the migration, and older backups stay restorable. Directory entries: id, name (case-insensitively unique via `idx_merchants_name`), optional default expense category, archived flag.

**Behaviour**
- Saving a transaction registers its merchant if new and normalises the spelling to the directory's (`keells` → `Keells`). Using an archived merchant un-archives it. Transfers carry no merchant.
- Rename rewrites the name on transactions, quick entries and recurring rules in one DB transaction; collisions are refused.
- Delete is allowed only when nothing refers to the merchant; otherwise it must be archived, so history can never be orphaned or altered.
- Directory stats: transaction count, last date, total spent **per currency** (currencies are never summed together; income does not count as spending). Detail screen adds a 6-month spend view and the merchant's transaction list.
- Transaction form: suggestions come from the active directory; choosing a merchant pre-fills its default category only if none is chosen and the kind fits.
- Transactions filter: new multi-merchant filter (search dialog).
- Migration v7: creates the table and unique index, back-fills from existing history using the most frequent spelling. Restoring a pre-v7 backup rebuilds the directory. Both are idempotent.
- UI: More → Merchants (`/merchants`, `/merchants/:id`).

**Verification (executed):** format clean (194 files), analyze clean, `flutter test` **218 passed, 0 failed** (was 196). New: 13 merchant repository tests, a v6→v7 data-backfill migration test plus v6 added to the migration loop, an old-backup restore test, 5 widget tests (light/dark, empty, search, dialog), 1 performance test. Directory query at 20,000 transactions / 200 merchants: 36 ms (a first version with a direct join took 1,676 ms and was replaced).

**Not verified:** the screens have not been run on a device or emulator, and no screenshots were taken. Foreground layout on tablets/desktop is untested. Merchant names are matched by text, so two merchants that differ only by punctuation are distinct.

**Open items for later phases:** the older `merchantTotals` analytics helper sums across currencies (Phase 2/10 follow-up); the merchant filter has no indicator chip on the Transactions screen beyond the existing filter badge; no merge-merchants action (not requested).

---

# Phase 4 results — Tag management (2026-12-23)

**Findings before work (D-4 confirmed):** tags were only `id` + case-sensitive unique `name`; no colour, archive, merge or manager screen. `transaction_tags.tag_id` has no `ON DELETE`, so a naive tag delete would fail the foreign key. The transaction form took tags as free text only, with no suggestions.

**Implemented**
- Schema v8 (additive): `tags.color_value` (nullable) and `tags.is_archived` (default false). Existing tags keep working: no colour means a stable default derived from the name.
- `TagRepository`: create, rename/recolour, archive/restore, **merge** (moves links, ignores transactions that already carry both, removes the source, one DB transaction), **delete** (detaches the tag from its transactions; transactions and balances are untouched). Names are unique case-insensitively. Every operation is audited without amounts.
- Screens: More → Tags (`/tags`) with search, usage counts, last use, archived toggle; tag detail (`/tags/:id`) with edit, merge into…, archive, delete (confirmation states how many transactions are affected) and the tag's transactions.
- Filtering: multiple tags with **Any / All** match mode (new `TransactionFilter.tagMatchAll`, shown when two or more tags are selected). Archived tags are hidden from the filter unless already selected.
- Transaction form: existing active tags appear as tap-to-add suggestions; using an archived tag by name restores it.

**Verification (executed):** format clean (199 files), analyze clean, `flutter test` **239 passed, 0 failed** (was 218). New: 11 tag repository tests (create/duplicates, defaults, counts/search, rename, merge incl. duplicate-link and balance checks, merge rollback, delete, archive/restore, any-vs-all filter, edit re-linking), v7→v8 migration test with data plus v7 added to the migration loop (v1–v7 all upgrade), 2 backup tests (pre-v8 backup restores with defaults; colour/archive round-trip), 5 widget tests (light/dark, empty, search, dialog), 1 performance test (30 tags, 20,000 transactions: directory 49 ms, all-of-2 filter 9 ms, merge of ~670 links 78 ms).

**Not verified:** screens were not run on a device; no screenshots. The Any/All control in the filter sheet and the suggestion chips in the transaction form are not covered by widget tests (the underlying filter and repository logic is). Merging cannot be undone. Templates do not store tags, so merge/delete do not affect them.

---

# Phase 5 results — Audit history (2026-12-23)

**Findings before work (D-5 confirmed, coverage gaps found).** About 40 call sites already audited transactions, accounts, budgets, goals, bills, subscriptions, recurring rules, fixed deposits, categories, merchants and tags. **Not** audited: backup created / restored / failed, financial-data wipe, PIN set/changed/removed, biometric toggle, auto-lock change, recovery password, forgotten-PIN reset, full reset, and primary-currency / week-start changes. A subtle trap: restore and wipe replace the audit table itself, so those events have to be written *after* the replacement.

**Implemented**
- New read-only screen More → Activity history (`/activity`): newest first, day headings, text search, filter chips (Transactions, Accounts, Budgets, Savings goals, Bills & subscriptions, Categories/merchants/tags, Backup & restore, Security, Settings) combinable with a date range, paging ("Load more"). Tapping an entry shows time, type, action, the record's current name (or "no longer exists"), its reference id, details, and an **Open record** button when the record still exists. Money figures in details are hidden when privacy mode is on. The footer states plainly that the log is **not tamper-proof**.
- No write or delete path exists in the viewer's repository.
- New events: backup saved (encrypted or not), restore, restore failed (nothing changed), financial data cleared, PIN set / changed / removed / reset via recovery, biometrics on/off, auto-lock changed, recovery password set / changed, wrong-PIN lockout, full reset, and regional profile changes (currency, week start; never name or email). Security events are fire-and-forget so auditing can never delay or block unlocking; `auditEvent` swallows its own errors.
- Schema v9: two additive indexes on `audit_logs` (`created_at`; `entity_type, entity_id`).

**Secrets.** Detail text only ever holds durations, row counts, currency codes, "encrypted"/"not encrypted". A test sets a PIN, a recovery password and email, runs every security action, then asserts none of them (nor any secure-storage value) appears anywhere in the log.

**Verification (executed):** format clean (204 files), analyze clean, `flutter test` **266 passed, 0 failed** (was 239). New: 17 audit unit tests (queries, filters, `%` searched literally, references for existing and deleted records, descriptions, group coverage, backup/restore/failed-restore/wipe events, profile privacy, error-swallowing, security events incl. no-secret check), 8 widget tests (light/dark, empty, group filter, search, details, deleted record, app-level event, privacy mode), v8→v9 migration (v1–v8 all upgrade and gain the indexes), performance at 50,000 entries: first page 3 ms, group filter 5 ms, date range 1 ms, references 3 ms.

**Existing tests changed, and why:** the three backup tests that compare per-table row counts now assert that `audit_logs` grew by exactly the one restore event and everything else is identical; the two logout widget tests scroll further so the button clears the floating bottom bar (the More list grew; the screen itself already has bottom padding).

**Not verified / limitations:** not run on a device; no screenshots. Theme, notification and other preference changes are not audited (they live in preferences, not the database). Entries older than this phase have no security/backup history. The log is unbounded (no retention or export). Any user with the device unlocked can read it; it is not encrypted until Phase 7 decides on database encryption.


## Phase 6 results — Notification completion

**Findings:** warm taps already carried item routes; gaps were taps dropped while locked, cold-start taps lost, no handling of deleted records, no read-marking on system tap, no resync after data changes, stale time zone, and unnoticed permission revocation.

**Changes:** JSON payload `{v,r,k}` with route whitelist (`notification_payload.dart`); pending-tap controller delivered after unlock (`notification_navigation.dart`); launch payload read at bootstrap; `resolve()` falls back to `/notifications?missing=1`; `markReadByKey`; debounced auto-resync provider; `refreshTimeZone()`; `permissionGranted()` plus a "Notifications are blocked" warning; collision-safe notification ids.

**Decision:** keep `flutter_local_notifications` at 22.3.3.

**Tests:** 21 unit tests (`notification_routing_test.dart`), 7 widget tests (`notification_tap_test.dart`), 1 added to `notification_screens_test.dart`. Full suite: 295 passed, 0 failed; format and analyze clean.

**Limitations:** no Android device/emulator was available, so device behaviour (delivery, boot rescheduling, permission prompts) is NOT verified; a time-zone change while closed applies at next launch.


## Phase 7 results — Security

**Implemented:** PIN/password hash cost 10 000 → 100 000 with the cost stored beside the hash, transparent upgrade of legacy hashes at the next successful verification, hashing off the UI isolate (`PinHasher.hashAsync`); Android `FLAG_SECURE` (MainActivity channel, `ScreenProtectionController`, Security-settings switch, default on); `pinHasherProvider` so tests can lower the cost.

**Proposed, not implemented:** database encryption → `docs/DB_ENCRYPTION_PROPOSAL.md` (random Keystore-held key, never the PIN; migration with rollback). Awaiting a decision. Finding: the locked `sqlcipher_flutter_libs` is the end-of-life 0.7.0+eol transitive package and should not be adopted.

**Reviewed, no change needed:** `allowBackup=false`; no INTERNET permission outside debug/profile manifests; no logging of secrets; backup KDF 120 000 iterations with AES-GCM; backup/restore validation.

**Tests:** `security_hardening_test.dart` (6), legacy-upgrade and default-cost tests in `pin_service_test.dart`. Full suite 303 passed, 0 failed; format and analyze clean.

**Not verified:** `FLAG_SECURE` and the Kotlin channel on a device. `flutter build apk --debug` was attempted and the Gradle daemon disappeared unexpectedly after 578 s (environment problem, not diagnosed); so the Kotlin change has not been compiled. Diagnosing the Android build belongs to Phase 12.


## Phase 8 results — Settings

**D-6 date format (done):** `DateStyle` (device default / day first / month first / year first ISO), `AppDates` formatters (`lib/core/utils/app_dates.dart`) replace 66 hard-wired `DateFormat` calls in 35 files; `DateStyleController` persists the choice (`date_style`); a "Date format" selector with a live example sits in More → Appearance. Changing it rebuilds every screen on the navigation stack. CSV exports, backup file names and the backup format keep fixed formats on purpose (machine-readable, unambiguous); the PDF report follows the preference. Times are unchanged (still follow the device).

**D-7 reduced transparency (done):** cards now use new palette tokens `solidFill`/`solidBorder` instead of the translucent glass border that vanished on light backgrounds. Verified by test: text on the opaque card ≥ 4.5:1 and the outline ≥ 3:1 against the page and the card in both themes; no `BackdropFilter` anywhere when enabled. The setting still also follows the OS high-contrast flag (documented, unchanged).

**Regression caught by the suite:** the first layout of the date selector overflowed at 1.5x/2x text scale (accessibility tests); fixed with a full-width dropdown.

**Tests:** `app_dates_test.dart` (15), `settings_display_test.dart` (5). Full suite 323 passed, 0 failed; format and analyze clean.

**Not done / limitations:** no 12/24-hour time preference (not requested); no first-day-of-week change (already a separate setting in the calendar); verified in tests only, not visually on a device.


## Phase 9 results — UI/UX polish and responsive layouts

**Shared error component:** `ErrorState` (`lib/design_system/components/error_state.dart`) replaces 34 ad-hoc load-failure handlers (bare text, text buttons, differing wording, several with no retry). Full-screen and compact (dashboard-card) forms; plain-language message, "Your data is safe on this device", a Retry action wired to `ref.invalidate`, announced as a live region, never prints the exception. A transaction-detail error that wrongly said "no longer exists" now says it could not be loaded.

**Bug found by the new tests and fixed:** merchant rows overflowed (a `ListTile` trailing amount consumed the whole tile) on a 320 px phone at 2x text; the amount is now bounded and scales down.

**Responsive verification (widget tests, not devices):** 4 sizes (320x568, 390x844, 820x1180, 1366x768) x light/dark with solid surfaces and 1.3x text: all tabs lay out without overflow; contrast, tap-target and label guidelines pass with reduced transparency in both themes; merchants and tags fit 320 px at 1x and 2x text.

**Not done, by decision:** desktop master-detail panes. Windows is not confirmed as in scope (open question since Phase 1); the existing sidebar/rail shell and two-column dashboard already adapt to wide windows, and pushed screens are held to a readable 840 px column. Revisit only if Windows is approved.

**Not covered:** the audit-history, notification, backup and security-settings screens were not re-swept at 320 px / 2x text; on-device visual review and screenshots are pending (no device).

**Tests:** `polish_test.dart` (15), `new_screens_polish_test.dart` (6). Full suite 344 passed, 0 failed; format and analyze clean.


## Phase 10 results — Database integrity and performance

**Measured first (50,000 fictional transactions, debug-mode Dart on a desktop CPU, so absolute numbers are pessimistic for release builds and unrepresentative of a phone):** history, filters, search, dashboard, merchant/tag directories, balances, single writes, export, integrity pragmas and backup/restore were all fine (each under about 1.2 s; page loads and writes under 60 ms). The one real hotspot was the report/health path, which loaded **every transaction row into memory** and re-ran O(months x accounts x rows) loops: about 960 ms to load + 514 ms net-worth history + 801 ms six-month trend, i.e. ~2.3 s each time Reports or Health opened or any transaction changed.

**Fix (behaviour-preserving):**
- Net worth now comes from per-account totals computed by SQLite in one pass (`AnalyticsRepository.ledger`, `Ledger`, `netWorthSeries`); the six-month trend is one indexed aggregate query per month. At 50k rows: ledger ~50 ms, trend ~2 ms (about 40x faster), and memory no longer grows with history.
- The `ledger_equivalence_test` tests prove the new results equal the original in-memory `netWorthHistory`/`monthlyTrend` over randomised data (several accounts, a liability, a foreign-currency account, cross-currency transfers, an account created after its first transaction, a hidden account, a closed deposit, future-dated entries, 1 and 3 year ranges). The original functions remain as the oracle and for unit tests.
- Removed `allTransactionsProvider` / `watchAllTransactions` so nothing can accidentally reload the full table.

**Integrity tooling (new):** `DatabaseIntegrity` (`lib/core/database/integrity.dart`) runs SQLite `integrity_check` and `foreign_key_check` plus logical checks: dangling bill/subscription payments, recurring items marked posted whose transaction is gone, merchants missing from the directory, transfers without a destination, split totals that do not add up, transaction/account currency mismatches. Reports counts only, never record contents. Safe automatic repair covers only the first three (mirrors what deleting a transaction already does) and writes one audit entry. Surfaced as "Data health" in Backup & restore, with a confirmation before repair. The zero-amount check was dropped because the schema already forbids it.

**Scale suite:** `test/unit/scale_test.dart` runs the hot paths at 1k / 5k / 20k / 50k rows (fictional, seeded dataset in `test/helpers/dataset.dart`) with printed timings and generous limits, including backup, restore, integrity and merchant-directory rebuild; restore preserves the row count and the result passes the integrity check.

**Considered, not changed:** WAL journal mode (would add -wal/-shm files and cannot be verified on a device here); more indexes (the query plans already use the existing ones; the new queries use `idx_tx_date`); paging the export and the transactions list (export is 1.1 s at 50k).

**Limitations:** numbers are from a desktop JIT test run, not a phone, and not release (AOT) mode; the real on-device check is pending. Restore holds the whole backup in memory (18 MB JSON at 50k rows) — acceptable, but very large receipts sets are untested. A 50k-row *file* database (not in-memory) was not benchmarked.

**Tests:** `ledger_equivalence_test.dart` (8), `integrity_test.dart` (7), `data_health_test.dart` (3), `scale_test.dart` (20). Full suite 386 passed, 0 failed; format and analyze clean.

## Phase 11 results — Full testing

**Executed (this machine, 2026-12-23):** `dart format --set-exit-if-changed` clean, `flutter analyze` no issues, `flutter test --coverage` **436 passed, 0 failed**.

**Coverage (hand-written code, generated `*.g.dart` excluded):** 66.0% of lines (8233/12471), up from 50.7% (6307/12444) at the start of the phase. Counting generated files it is 47.9%, which is not comparable to the baseline.

**New real-database widget flows** (`test/helpers/real_db_harness.dart`, in-memory SQLite, real repositories and providers, no mocks): transaction form (12), transactions list/search/delete/undo/duplicate, accounts (9), budgets and goals (8), reports/health/forecast/insights/weekly review (14, light/empty/hidden-balance/320 px).

**Defects found by these tests and fixed:**
1. Double-tapping Save on the transaction form created two transactions (re-entry guard added).
2. Empty amount showed "Invalid amount: " (now "Enter an amount."; cross-currency received amount has its own message).
3. Transaction search treated `%` as match-everything and `_` as a wildcard (literal substring match, also in audit search).
4. Two accounts could share a name (case-insensitive uniqueness enforced on create and rename).
5. Adjust-opening-balance dialog leaked its text controller.
6. Reports "Spending" tab overflowed by 17 px at 320 px wide (amounts and names now shrink/ellipsize).
7. Remaining ad-hoc error handlers in transaction list and dashboard cards moved to `ErrorState`.

**NOT executed:**
- Windows integration test (`integration_test/app_flow_test.dart -d windows`): blocked, plugin symlinks need Windows Developer Mode (an OS setting I did not change).
- Any Android emulator or physical-device test, and `flutter build apk` (the debug build crashed the Gradle daemon in Phase 7). FLAG_SECURE and notification delivery therefore remain unverified on a device.

**Still thin:** lock screen PIN flows, bills/subscriptions/recurring forms, categories, export, fixed deposits, onboarding (covered by unit tests of their logic, not by full UI flows).

## Phase 12 results — Android release preparation and platform evaluation

**Executed:**
- `flutter build apk --debug`: **succeeded** (first cold build 570 s, incremental 65 s). This also confirms the Phase 7 Kotlin (`FLAG_SECURE` channel) compiles; the Phase 7 daemon crash did not recur.
- `flutter build apk --release`: **refused by design** (see below), in 14 s.
- Android **emulator** (Pixel 8 Pro AVD, API 37 google_apis_playstore x86_64 image, not a physical device): `integration_test/app_flow_test.dart` **passed** (onboarding, profile, account, expense, reports, backup screen).
- On the same emulator, with the app running: the window carries `FLAG_SECURE` and `adb screencap` returned an all-black image. (One earlier install of an APK built before that check showed no flag; I could not explain that, and after rebuilding from the final source it was present again on two launches.)
- Final `dart format` and `flutter analyze`: clean.

**Changed:**
- `android/app/build.gradle.kts`: release builds no longer fall back to the debug key. A Gradle guard fails any assemble/bundle/package *Release* task with a clear message when `android/key.properties` is missing. Verified.
- `integration_test/app_flow_test.dart`: fixed a test timing bug (it did not wait for the background password-hash isolate after Finish). Not an app defect.
- `docs/RELEASE.md`: corrected the signing statement and added a release checklist.

**Blockers (owner action required):**
1. No release keystore / `key.properties`. A release APK/AAB cannot be produced or signed until you create one (instructions in `docs/RELEASE.md`). I did not create or invent a key.
2. Android SDK licences: `flutter doctor` reports status unknown (builds still work here).
3. Application ID `com.novacoretechs.expenso_v2` needs your confirmation; it is permanent once published.

**Not done / not verified:** any release (AOT/R8) build or run, merged release manifest inspection (the debug manifest adds INTERNET), physical-device testing, notification delivery on a device, biometric on a device, Play Store listing assets/privacy policy. R8 shrinking stays off.

**Platform evaluation:** Android is the only platform built *and* run (debug, emulator). Windows: project exists, Developer Mode blocks plugin symlinks so it was neither built nor tested. iOS/macOS need a Mac; Linux not tried; web is out of scope. No support is claimed beyond Android.

## Phase 13 results — CI/CD and code quality

**Lints:** `analysis_options.yaml` now enables `unawaited_futures`, `cancel_subscriptions`, `close_sinks`, `avoid_print`, `always_declare_return_types`, `prefer_final_locals`, `prefer_single_quotes`, `unnecessary_lambdas`, `use_super_parameters` on top of `flutter_lints`. First run: 15 findings (200 more from `avoid_redundant_argument_values`, which I judged pure noise and left out). Fixed, none suppressed: 8 deliberate fire-and-forget navigation/haptic calls now say so with `unawaited(...)`, 5 auto-fixes, and two test leaks (an unclosed `StreamController`, an unawaited future in the DB harness). `flutter analyze`: no issues.

**CI (`.github/workflows/ci.yml`):** format, analyze, tests now run with coverage and print a hand-written-code coverage figure; a guard fails the build if a keystore, `key.properties` or `.env` file is tracked; `flutter pub outdated` is reported (informational); a new `android-debug-build` job builds a debug APK on JDK 17. Release builds are intentionally not in CI (they need the owner's keystore). The workflow file is valid YAML but has **not run on GitHub** (nothing pushed).

**Dependencies:** `flutter pub outdated` shows only minor/patch updates for direct dependencies (drift 2.36, file_picker 13.6, go_router 18.2, local_auth 3.0.4, pdf 3.14, ...) plus `flutter_local_notifications` 23 (blocked by the SDK `android-37` resolution issue noted in RELEASE.md). I did **not** upgrade: drift would need generated code regenerated and an on-device re-check, and none is a known security fix. Recommend a dedicated, tested upgrade pass before release.

**Left as is:** `lintVital` stays disabled in `android/build.gradle.kts`: AGP's vital-lint crashes inside third-party plugin modules (documented in the file). `flutter analyze` plus the debug build cover our own code.

**Verified:** `dart format` clean, `flutter analyze` clean, `flutter test` 436 passed, 0 failed.

## Phase 14 results — Documentation and release candidate

README, STATUS and ARCHITECTURE brought in line with the code (schema v9, merchants/tags/audit/date format/notification routing, signing behaviour, test and platform claims; several stale statements such as "no INTERNET on release build" and "debug and release APKs build" were corrected because they had not been verified). Added `CHANGELOG.md` and `docs/RELEASE_CANDIDATE.md` with the final acceptance table. Final run: format clean, analyze clean, tests below.
