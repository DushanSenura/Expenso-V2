# Test report

Run on the development machine (Windows, Flutter 3.44.1 / Dart 3.12.1) after
the final changes of this pass. Fictional data only.

| Check | Result |
|---|---|
| `dart format --set-exit-if-changed lib test integration_test` | clean |
| `flutter analyze` | no issues |
| `flutter test --coverage` | **533 passed, 0 failed** |
| Hand-written line coverage (generated `.g.dart` excluded) | **80.5%** (10,473 / 13,015) |
| Same, also excluding Drift table-definition files | about 82% |

Earlier baselines: 436 tests / 66.1% at the start of this pass; 476 / 70.6%
and 490 / 75.3% along the way.

## What the suite covers

* Receipt encryption (`test/unit/receipt_encryption_test.dart`, 8 tests; a backup round trip between two differently keyed stores; `test/widgets/receipt_thumb_test.dart`): ciphertext hides content, unique nonces, wrong key and tampering detected, legacy plaintext read and migrated once, restore re-encrypts, about 270 ms for a 1 MB image on desktop.

* Money, ledger and derived balances; financial integrity (payment rollback,
  pending allocations, merchant currency guard, month/year/leap boundaries).
* Database: 1 to 10 migrations, integrity checks, **encryption** (17 tests:
  new install, migration, safety copy, crash recovery at each step, wrong and
  missing key, start fresh, end-to-end through `AppDatabase`).
* Subcategories (rules, cycles, archive, delete guards, roll-up, budgets,
  filters, export labels, backup round trip, v9 backup).
* Backup/restore: round trip, encryption, wrong password, tampering, legacy
  iteration count, rollback. Export (CSV injection, PDF).
* Real-database widget flows: transactions, accounts, budgets, goals, reports,
  categories, bills and subscriptions, recurring and fixed deposits, lock screen,
  profile setup, tags and merchants, automatic savings, filter sheet.
* A 20-screen sweep at 2x text on a small phone, dark with 1.5x text and reduced
  transparency, and landscape: no overflow.
* Scale: 1k / 5k / 20k / 50k rows in memory, plus 1k / 10k / 20k / 50k on a
  real file, **plain and encrypted** (`test/unit/encrypted_file_scale_test.dart`).

## Encrypted-file timings (desktop, debug mode, milliseconds, plain to encrypted)

| Rows | Balances | Account filter | Integrity check | File size |
|---|---|---|---|---|
| 1,000 | 11 to 1 | 5 to 1 | 10 to 4 | 500 KB to 500 KB |
| 10,000 | 6 to 5 | 3 to 3 | 29 to 41 | 2.9 MB to 2.9 MB |
| 20,000 | 27 to 100 | 4 to 15 | 66 to 146 | 5.6 MB to 5.6 MB |
| 50,000 | 87 to 292 | 16 to 35 | 176 to 363 | 13.9 MB to 14.0 MB |

Everyday screens (history page, text search, dashboard, trend) stay under
10 ms in both modes. Encryption roughly doubles to triples the slowest
full-table operations at 50k rows; all remain far below a second. These are
desktop numbers; a phone will be slower and has **not** been measured.

## Integration tests (Android emulator only)

`app_flow_test`, `notification_delivery_test`, `database_encryption_test`:
passed on the Pixel 8 Pro AVD (API 37). Not a physical-device result; see
`DEVICE_TEST_REPORT.md`.

## Not tested

Physical devices; reboot and time-zone notification behaviour; biometrics on
hardware; release (signed, shrunk) build; Windows/iOS/macOS/Linux (out of
scope); GitHub Actions (never observed running); independent security review.
