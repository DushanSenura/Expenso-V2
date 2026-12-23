# Changelog

## 2.0.0+1 — release candidate (not yet released)

Completion pass on the offline-first V2 app. No cloud, backend or network features were added.

### Added
- Database encryption at rest (SQLite3 Multiple Ciphers). Random 256-bit key in the platform secure store; existing plaintext databases migrate in place with verification and a safety copy; a clear screen appears if the key is lost. Schema is unchanged.
- Receipt images are encrypted at rest (AES-256-GCM, key derived from the database key); existing receipts are converted in place at the next start.
- Subcategories (one level) with roll-up in reports, budgets, filters and exports; schema v10.
- Backup key derivation raised to 310,000 iterations (older backups still open); warnings before saving unencrypted backups, CSV and PDF files.
- Merchant directory (list, add, edit, archive, delete-if-unused, search, history, spend, filter) and transaction-form merchant field.
- Tag manager (colour, rename, merge, archive, delete, usage, any/all filtering).
- Read-only activity history (audit log) with search and filters; secrets are never shown.
- Notification taps open the specific bill, subscription, deposit, goal or budget; reminders resync when data changes; a warning shows when notifications are blocked.
- Date-format preference; opaque, outlined cards for Reduce transparency.
- Android screenshot / app-switcher protection (`FLAG_SECURE`, on by default).
- Data health check with confirmed, audited repairs.
- Shared `ErrorState` widget with Retry.

### Changed
- PIN and password hashing raised to 100,000 PBKDF2 iterations (old hashes upgrade on next successful use; hashing runs off the UI thread).
- Reports and Financial health use database aggregates instead of loading every transaction (about 40x faster at 50,000 rows, results proven equal).
- Release builds are refused without a release keystore (no debug-key fallback).
- Stricter lints; CI adds coverage, a secret-file guard and a debug APK build.

### Fixed
- Recurring transactions posted on the wrong date; deleting a transaction now un-pays the bill it paid.
- Double-tapping Save created two transactions.
- Search treated `%` and `_` as wildcards.
- Two accounts could share a name.
- Empty amount showed "Invalid amount: ".
- Dialog controller leak when adjusting an opening balance.
- Reports Spending tab overflow on 320 px screens.

### Database
- Schema v9 (merchants, tag colour/archive, audit indexes). Migrations tested from v1.

### Known gaps
See `docs/RELEASE_CANDIDATE.md`.
