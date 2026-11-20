# Security and privacy review

Scope: the Expenso V2 source in this repository. Reviewed by reading the code
and by tests; there has been no independent penetration test.

## Principles

* Data stays on the device. The app declares no internet permission of its
  own, makes no network calls, has no analytics, ads or crash reporters, and
  does no cloud sync.
* The only ways data leaves the device are explicit user actions: saving a
  backup, a CSV or a PDF to a place the user picks.

## Findings and how they are handled

| Area | Status |
|---|---|
| **App lock PIN** | 6 digits. Stored as PBKDF2-HMAC-SHA256 (10 000 iterations, random 16-byte salt) in platform secure storage. Compared in constant time. Never logged. Escalating lockout after 5 failures (30 s doubling). |
| **PIN scope** | The PIN gates the UI. It does **not** encrypt the database. A device without screen lock or disk encryption exposes the SQLite file. This is stated in the About screen. |
| **Biometrics** | Optional, via `local_auth`; the PIN is always the fallback. Failures degrade to "not available", never to "unlocked". |
| **Forgotten PIN** | No remote reset exists. "Forgot PIN" asks for the email and password chosen at profile setup (stored only as a salted PBKDF2 hash in secure storage, with the same escalating lockout as the PIN); on a match the PIN is removed and a new one is requested. Profiles with no stored password, or users who forget it too, can erase all local data after an explicit confirmation. |
| **Backups** | Versioned JSON. Optional AES-256-GCM encryption with a PBKDF2-HMAC-SHA256 key (120 000 iterations, random salt and nonce); tampering and wrong passwords are detected. The PIN, its hash and biometric settings are never included. |
| **Restore** | Validates format, version, table and column names before touching data; runs in one transaction; checks foreign keys and row counts; rolls back on any failure. Table and column names in SQL come only from the app's own schema, never from the file. |
| **SQL injection** | All user text goes through Drift or bound parameters. The few interpolated identifiers (table names in backup, restore and wipe) are drawn from `db.allTables` and validated against the schema. |
| **CSV export** | Cells beginning with `=`, `+`, `-`, `@`, tab or CR get a leading apostrophe to prevent spreadsheet formula injection. |
| **Receipts** | Stored by random file name in the app's documents folder; names are validated (no paths, no `..`) before any file operation, including names read from a backup. |
| **Logging** | No `print` or logging of balances, amounts, PINs or personal data. Errors shown to users are plain messages, never stack traces. |
| **Secrets** | None in the source. No API keys exist. |
| **Android auto-backup** | Disabled (`allowBackup=false`), so Android does not copy the database or preferences to Google Drive behind the user's back. |
| **iOS/iCloud** | Device backups made by the user's iCloud or iTunes settings can include app files. Use device-level controls if that is not wanted. |
| **Permissions** | Camera and photo library (receipts, profile picture), biometrics, notifications (and boot-completed so Android can restore reminders). Requested only when the feature is used. |
| **Clipboard / screenshots** | Not restricted. Balances can be hidden with privacy mode, but there is no screenshot blocking. |
| **Dependencies** | Only well-known packages are used; see `pubspec.yaml`. Run `flutter pub outdated` and re-check before each release. |

## Known limitations

* No database-at-rest encryption (would need SQLCipher; not implemented).
* PINs are short; the lockout slows guessing but does not make a stolen,
  unencrypted database safe.
* The app cannot detect a rooted or jailbroken device.
* Backup passwords cannot be recovered.
